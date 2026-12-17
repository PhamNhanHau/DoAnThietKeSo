#!/usr/bin/env python3
"""
Closed-loop 2-frame Hardware Auto White Balance (Gray World) experiment
on isp_awb_pipeline.v (Degamma -> AWB Gray World + CCM -> Gamma).

Usage (from DoAnMonHoc/):
  python scripts/run_awb_experiment.py
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_image_experiment as img_exp  # noqa: E402
import run_isp_experiment as isp_exp  # noqa: E402

Pixel = img_exp.Pixel

CASTS: Dict[str, Tuple[str, Tuple[float, float, float]]] = {
    "warm_tungsten": ("Am vang den soi dot", (1.35, 1.00, 0.65)),
    "cool_shade": ("Am xanh bong ram", (0.72, 0.95, 1.40)),
    "green_fluorescent": ("Am xanh la den huynh quang", (0.85, 1.30, 0.85)),
}


def apply_linear_cast(pixels: List[Pixel], gains: Tuple[float, float, float]) -> List[Pixel]:
    """Simulate a physical illuminant color cast in linear-light space."""
    gr, gg, gb = gains
    out: List[Pixel] = []
    for r, g, b in pixels:
        rl = isp_exp.srgb_to_linear_f64(r) * gr
        gl = isp_exp.srgb_to_linear_f64(g) * gg
        bl = isp_exp.srgb_to_linear_f64(b) * gb
        out.append(
            (
                isp_exp.linear_to_srgb_f64(rl),
                isp_exp.linear_to_srgb_f64(gl),
                isp_exp.linear_to_srgb_f64(bl),
            )
        )
    return out


def python_gray_world_awb(
    pixels: List[Pixel], en_degamma: bool = True, en_gamma: bool = True
) -> Tuple[List[Pixel], Tuple[int, int, int]]:
    """Bit-exact Python model matching awb_gray_world + isp_awb_pipeline."""
    lin_px = [
        (
            isp_exp.DEGAMMA_LUT[r],
            isp_exp.DEGAMMA_LUT[g],
            isp_exp.DEGAMMA_LUT[b],
        )
        if en_degamma
        else (r, g, b)
        for r, g, b in pixels
    ]
    sum_r = sum(p[0] for p in lin_px)
    sum_g = sum(p[1] for p in lin_px)
    sum_b = sum(p[2] for p in lin_px)
    total_sum = sum_r + sum_g + sum_b

    def calc_gain(sc: int) -> int:
        if sc == 0 or total_sum == 0:
            return 4096
        g = (total_sum << 12) // (3 * sc)
        return max(2048, min(8192, g))

    gr, gg, gb = calc_gain(sum_r), calc_gain(sum_g), calc_gain(sum_b)
    qmat = [[gr, 0, 0], [0, gg, 0], [0, 0, gb]]
    out = isp_exp.fixed_isp_model(pixels, qmat, (0, 0, 0), en_degamma, en_gamma)
    return out, (gr, gg, gb)


def compile_awb_sim(project_dir: Path) -> Path:
    vvp_path = project_dir / "sim" / "awb_sim.vvp"
    cmd = [
        "iverilog",
        "-g2005",
        "-o",
        str(vvp_path),
        str(project_dir / "src" / "lut_srgb_degamma.v"),
        str(project_dir / "src" / "lut_srgb_gamma.v"),
        str(project_dir / "src" / "color_correction_core.v"),
        str(project_dir / "src" / "awb_gray_world.v"),
        str(project_dir / "src" / "isp_awb_pipeline.v"),
        str(project_dir / "tb" / "tb_awb_sim.v"),
    ]
    res = subprocess.run(cmd, cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"iverilog failed:\n{res.stderr}")
    return vvp_path


def run_cast(
    project_dir: Path,
    vvp_path: Path,
    cast_name: str,
    width: int,
    height: int,
    neutral_pixels: List[Pixel],
    results_dir: Path,
) -> Dict[str, object]:
    desc, cast_gains = CASTS[cast_name]
    cast_pixels = apply_linear_cast(neutral_pixels, cast_gains)

    hex_in = project_dir / "sim" / "awb_input_pixels.hex"
    with hex_in.open("w", encoding="ascii") as f:
        for r, g, b in cast_pixels:
            f.write(f"{r:02x}{g:02x}{b:02x}\n")

    cfg_path = project_dir / "sim" / "awb_cfg.txt"
    cfg_path.write_text(f"{width} {height} 1 1\n", encoding="ascii")

    res = subprocess.run(["vvp", str(vvp_path)], cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0 or "SIM_OK" not in res.stdout:
        raise RuntimeError(f"vvp failed for {cast_name}:\n{res.stdout}\n{res.stderr}")

    m = re.search(r"AWB_GAINS:\s+gain_r=(-?\d+)\s+gain_g=(-?\d+)\s+gain_b=(-?\d+)", res.stdout)
    hw_gains = (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else (0, 0, 0)

    out_lines = (project_dir / "sim" / "awb_output_pixels.hex").read_text(encoding="ascii").splitlines()
    rtl_pixels: List[Pixel] = []
    for line in out_lines:
        val = int(line.strip(), 16)
        rtl_pixels.append(((val >> 16) & 0xFF, (val >> 8) & 0xFF, val & 0xFF))

    if len(rtl_pixels) != len(cast_pixels):
        raise RuntimeError(f"Pixel count mismatch: expected {len(cast_pixels)}, got {len(rtl_pixels)}")

    py_pixels, py_gains = python_gray_world_awb(cast_pixels, en_degamma=True, en_gamma=True)
    bit_mismatches = sum(1 for a, b in zip(py_pixels, rtl_pixels) if a != b)

    in_mae, _, _, in_psnr = img_exp.compute_metrics(neutral_pixels, cast_pixels)
    awb_mae, _, _, awb_psnr = img_exp.compute_metrics(neutral_pixels, rtl_pixels)

    cmp_png = results_dir / f"awb_{cast_name}_compare.png"
    cw, ch, cmp_pixels = isp_exp.make_three_panel(width, height, neutral_pixels, cast_pixels, rtl_pixels)
    img_exp.write_png(cmp_png, cw, ch, cmp_pixels)

    return {
        "cast": cast_name,
        "desc": desc,
        "hw_gains": hw_gains,
        "py_gains": py_gains,
        "bit_mismatches": bit_mismatches,
        "in_mae": in_mae,
        "in_psnr": in_psnr,
        "awb_mae": awb_mae,
        "awb_psnr": awb_psnr,
        "cmp_png": cmp_png,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Closed-loop Hardware AWB experiment.")
    parser.add_argument("--width", type=int, default=160)
    parser.add_argument("--height", type=int, default=120)
    args = parser.parse_args()

    project_dir = Path(__file__).resolve().parent.parent
    results_dir = project_dir / "sim" / "results"
    results_dir.mkdir(parents=True, exist_ok=True)

    width, height, neutral_pixels = img_exp.generate_colorchecker_image(args.width, args.height)
    vvp_path = compile_awb_sim(project_dir)

    print("\n" + "=" * 116)
    print(
        f"{'Color Cast':<18} | {'Bit-Exact':<9} | {'HW Gains (Q4.12 R/G/B)':<23} | "
        f"{'Before AWB':<21} | {'After HW AWB':<21} | Output"
    )
    print("-" * 116)

    all_exact = True
    for name in CASTS:
        r = run_cast(project_dir, vvp_path, name, width, height, neutral_pixels, results_dir)
        exact_str = "PASS (0)" if r["bit_mismatches"] == 0 else f"FAIL ({r['bit_mismatches']})"
        if r["bit_mismatches"] != 0:
            all_exact = False
        gr, gg, gb = r["hw_gains"]
        gains_str = f"{gr}/{gg}/{gb}"
        before_str = f"{r['in_psnr']:5.2f} dB (MAE {r['in_mae']:5.2f})"
        after_str = f"{r['awb_psnr']:5.2f} dB (MAE {r['awb_mae']:5.2f})"
        print(
            f"{name:<18} | {exact_str:<9} | {gains_str:<23} | "
            f"{before_str:<21} | {after_str:<21} | {r['cmp_png'].name}"
        )

    print("=" * 116)
    print(f"3-panel PNGs (Neutral Ground Truth | Cast Input | HW AWB Output) saved in: {results_dir}")
    return 0 if all_exact else 1


if __name__ == "__main__":
    sys.exit(main())
