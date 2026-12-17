#!/usr/bin/env python3
"""
Real-image comparison experiment for isp_color_pipeline.v:
Compares naive Gamma-space (sRGB) CCM vs physically accurate Linear-Light ISP
(Degamma LUT -> 3x3 Q4.12 CCM -> Gamma LUT) against Float64 Linear-Light reference.

Usage (from DoAnMonHoc/):
  python scripts/run_isp_experiment.py --preset all
"""

from __future__ import annotations

import argparse
import math
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_image_experiment as img_exp  # noqa: E402

Pixel = img_exp.Pixel
Matrix3x3 = img_exp.Matrix3x3
Offset3 = img_exp.Offset3

ISP_PRESETS = ["white_balance", "vivid", "sepia", "bright_contrast"]


def srgb_to_linear_f64(u_u8: int) -> float:
    u = u_u8 / 255.0
    return u / 12.92 if u <= 0.04045 else ((u + 0.055) / 1.055) ** 2.4


def linear_to_srgb_f64(v: float) -> int:
    v = 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)
    s = 12.92 * v if v <= 0.0031308 else 1.055 * (v ** (1.0 / 2.4)) - 0.055
    return img_exp.clamp_u8(int(round(s * 255.0)))


DEGAMMA_LUT: List[int] = [
    img_exp.clamp_u8(int(round(srgb_to_linear_f64(i) * 255.0))) for i in range(256)
]
GAMMA_LUT: List[int] = [
    linear_to_srgb_f64(i / 255.0) for i in range(256)
]


def golden_linear_float_model(
    pixels: List[Pixel], mat: Matrix3x3, off: Offset3
) -> List[Pixel]:
    """Ideal Float64 Linear-Light ISP reference: sRGB -> linear -> CCM -> sRGB."""
    out: List[Pixel] = []
    or_f, og_f, ob_f = off[0] / 255.0, off[1] / 255.0, off[2] / 255.0
    for r, g, b in pixels:
        rl = srgb_to_linear_f64(r)
        gl = srgb_to_linear_f64(g)
        bl = srgb_to_linear_f64(b)

        ro = mat[0][0] * rl + mat[0][1] * gl + mat[0][2] * bl + or_f
        go = mat[1][0] * rl + mat[1][1] * gl + mat[1][2] * bl + og_f
        bo = mat[2][0] * rl + mat[2][1] * gl + mat[2][2] * bl + ob_f

        out.append((linear_to_srgb_f64(ro), linear_to_srgb_f64(go), linear_to_srgb_f64(bo)))
    return out


def fixed_isp_model(
    pixels: List[Pixel],
    qmat: List[List[int]],
    off: Offset3,
    en_degamma: bool,
    en_gamma: bool,
) -> List[Pixel]:
    """Bit-exact Python model matching isp_color_pipeline.v."""
    stage1 = [
        (DEGAMMA_LUT[r], DEGAMMA_LUT[g], DEGAMMA_LUT[b]) if en_degamma else (r, g, b)
        for r, g, b in pixels
    ]
    stage2 = img_exp.fixed_q4_12_model(stage1, qmat, off)
    if not en_gamma:
        return stage2
    return [(GAMMA_LUT[r], GAMMA_LUT[g], GAMMA_LUT[b]) for r, g, b in stage2]


def make_three_panel(
    width: int,
    height: int,
    left: List[Pixel],
    mid: List[Pixel],
    right: List[Pixel],
    gap: int = 4,
) -> Tuple[int, int, List[Pixel]]:
    """Combine Original | sRGB CCM | Linear-Light ISP side-by-side."""
    out_w = width * 3 + gap * 2
    out: List[Pixel] = []
    sep = [(255, 255, 255)] * gap
    for y in range(height):
        s = y * width
        e = s + width
        out.extend(left[s:e])
        out.extend(sep)
        out.extend(mid[s:e])
        out.extend(sep)
        out.extend(right[s:e])
    return out_w, height, out


def compile_isp_sim(project_dir: Path) -> Path:
    vvp_path = project_dir / "sim" / "isp_image_sim.vvp"
    cmd = [
        "iverilog",
        "-g2005",
        "-o",
        str(vvp_path),
        str(project_dir / "src" / "lut_srgb_degamma.v"),
        str(project_dir / "src" / "lut_srgb_gamma.v"),
        str(project_dir / "src" / "color_correction_core.v"),
        str(project_dir / "src" / "isp_color_pipeline.v"),
        str(project_dir / "tb" / "tb_isp_image_sim.v"),
    ]
    res = subprocess.run(cmd, cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"iverilog failed:\n{res.stderr}")
    return vvp_path


def run_hw_mode(
    project_dir: Path,
    vvp_path: Path,
    width: int,
    height: int,
    qmat: List[List[int]],
    off: Offset3,
    en_degamma: int,
    en_gamma: int,
    input_pixels: List[Pixel],
) -> Tuple[List[Pixel], int]:
    cfg_lines = [
        f"{width} {height} 0 {en_degamma} {en_gamma}",
        f"{qmat[0][0]} {qmat[0][1]} {qmat[0][2]}",
        f"{qmat[1][0]} {qmat[1][1]} {qmat[1][2]}",
        f"{qmat[2][0]} {qmat[2][1]} {qmat[2][2]}",
        f"{off[0]} {off[1]} {off[2]}",
    ]
    (project_dir / "sim" / "isp_cfg.txt").write_text("\n".join(cfg_lines) + "\n", encoding="ascii")

    res = subprocess.run(["vvp", str(vvp_path)], cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0 or "SIM_OK" not in res.stdout:
        raise RuntimeError(f"vvp failed:\n{res.stdout}\n{res.stderr}")

    out_lines = (project_dir / "sim" / "isp_output_pixels.hex").read_text(encoding="ascii").splitlines()
    rtl_pixels: List[Pixel] = []
    for line in out_lines:
        val = int(line.strip(), 16)
        rtl_pixels.append(((val >> 16) & 0xFF, (val >> 8) & 0xFF, val & 0xFF))

    if len(rtl_pixels) != len(input_pixels):
        raise RuntimeError(f"Pixel count mismatch: expected {len(input_pixels)}, got {len(rtl_pixels)}")

    fixed_ref = fixed_isp_model(input_pixels, qmat, off, bool(en_degamma), bool(en_gamma))
    mismatches = sum(1 for a, b in zip(fixed_ref, rtl_pixels) if a != b)
    return rtl_pixels, mismatches


def run_preset(
    project_dir: Path,
    vvp_path: Path,
    preset_name: str,
    width: int,
    height: int,
    input_pixels: List[Pixel],
    results_dir: Path,
) -> Dict[str, object]:
    desc, mat, off = img_exp.PRESETS[preset_name]
    qmat = [[img_exp.float_to_q4_12(v) for v in row] for row in mat]

    # Mode A: Naive sRGB CCM (en_degamma=0, en_gamma=0)
    srgb_rtl, srgb_mis = run_hw_mode(project_dir, vvp_path, width, height, qmat, off, 0, 0, input_pixels)
    # Mode B: Linear-Light ISP (en_degamma=1, en_gamma=1)
    lin_rtl, lin_mis = run_hw_mode(project_dir, vvp_path, width, height, qmat, off, 1, 1, input_pixels)

    # Compare both against ideal Float64 Linear-Light reference
    ref = golden_linear_float_model(input_pixels, mat, off)
    srgb_mae, _, srgb_max, srgb_psnr = img_exp.compute_metrics(ref, srgb_rtl)
    lin_mae, _, lin_max, lin_psnr = img_exp.compute_metrics(ref, lin_rtl)

    cmp_png = results_dir / f"isp_{preset_name}_compare.png"
    cw, ch, cmp_pixels = make_three_panel(width, height, input_pixels, srgb_rtl, lin_rtl)
    img_exp.write_png(cmp_png, cw, ch, cmp_pixels)

    return {
        "preset": preset_name,
        "desc": desc,
        "mismatches": srgb_mis + lin_mis,
        "srgb_mae": srgb_mae,
        "srgb_max": srgb_max,
        "srgb_psnr": srgb_psnr,
        "lin_mae": lin_mae,
        "lin_max": lin_max,
        "lin_psnr": lin_psnr,
        "cmp_png": cmp_png,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Real-image ISP comparison experiment.")
    parser.add_argument("--input", type=str, default=None, help="Optional input image (.bmp, .ppm, .png, .jpg).")
    parser.add_argument(
        "--preset",
        type=str,
        default="all",
        choices=ISP_PRESETS + ["all"],
        help="Preset to run (default: all).",
    )
    parser.add_argument("--width", type=int, default=160)
    parser.add_argument("--height", type=int, default=120)
    args = parser.parse_args()

    project_dir = Path(__file__).resolve().parent.parent
    sim_dir = project_dir / "sim"
    results_dir = sim_dir / "results"
    results_dir.mkdir(parents=True, exist_ok=True)

    if args.input:
        width, height, input_pixels = img_exp.load_image(Path(args.input))
    else:
        width, height, input_pixels = img_exp.generate_colorchecker_image(args.width, args.height)

    hex_path = sim_dir / "isp_input_pixels.hex"
    with hex_path.open("w", encoding="ascii") as f:
        for r, g, b in input_pixels:
            f.write(f"{r:02x}{g:02x}{b:02x}\n")

    vvp_path = compile_isp_sim(project_dir)
    preset_list = ISP_PRESETS if args.preset == "all" else [args.preset]

    print("\n" + "=" * 108)
    print(f"{'Preset':<16} | {'Bit-Exact':<9} | {'sRGB CCM vs LinRef':<24} | {'Linear ISP vs LinRef':<24} | Output")
    print("-" * 108)

    all_exact = True
    for name in preset_list:
        r = run_preset(project_dir, vvp_path, name, width, height, input_pixels, results_dir)
        exact_str = "PASS (0)" if r["mismatches"] == 0 else f"FAIL ({r['mismatches']})"
        if r["mismatches"] != 0:
            all_exact = False
        srgb_str = f"PSNR {r['srgb_psnr']:5.2f} dB (MAE {r['srgb_mae']:.2f})"
        lin_str = f"PSNR {r['lin_psnr']:5.2f} dB (MAE {r['lin_mae']:.2f})"
        print(f"{name:<16} | {exact_str:<9} | {srgb_str:<24} | {lin_str:<24} | {r['cmp_png'].name}")

    print("=" * 108)
    print(f"3-panel PNGs (Original | sRGB CCM | Linear-Light ISP) saved in: {results_dir}")
    return 0 if all_exact else 1


if __name__ == "__main__":
    sys.exit(main())
