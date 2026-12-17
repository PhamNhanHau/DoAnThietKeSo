#!/usr/bin/env python3
"""
Real-image precision comparison:
  8-bit sRGB CCM vs 8-bit Linear-Light ISP vs 12-bit Linear-Light ISP
against the ideal Float64 Linear-Light reference.

Usage (from DoAnMonHoc/):
  python scripts/run_isp_12b_experiment.py --preset all
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Tuple

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import run_image_experiment as img_exp  # noqa: E402
import run_isp_experiment as isp8_exp  # noqa: E402

Pixel = img_exp.Pixel
Matrix3x3 = img_exp.Matrix3x3
Offset3 = img_exp.Offset3

ISP_PRESETS = ["white_balance", "vivid", "sepia", "bright_contrast"]
FALLBACK_IVERILOG_BIN = Path(r"D:\Tool\IcarusVerilog\iverilog\bin")


def find_tool(name: str) -> str:
    found = shutil.which(name)
    if found:
        return found
    candidate = FALLBACK_IVERILOG_BIN / f"{name}.exe"
    if candidate.exists():
        return str(candidate)
    sys.exit(f"ERROR: cannot find '{name}' (add Icarus Verilog to PATH).")


def clamp_u12(v: int) -> int:
    return 0 if v < 0 else (4095 if v > 4095 else v)


DEGAMMA_12B_LUT: List[int] = [
    clamp_u12(int(round(isp8_exp.srgb_to_linear_f64(i) * 4095.0))) for i in range(256)
]
GAMMA_12B_LUT: List[int] = [
    isp8_exp.linear_to_srgb_f64(i / 4095.0) for i in range(4096)
]


def fixed_isp_12b_model(
    pixels: List[Pixel],
    qmat: List[List[int]],
    off: Offset3,
) -> List[Pixel]:
    """Bit-exact Python model matching isp_awb_pipeline_12b.v (en_degamma=1, en_gamma=1, en_awb=0)."""
    out: List[Pixel] = []
    off12 = [o << 4 for o in off]
    for r, g, b in pixels:
        rl = DEGAMMA_12B_LUT[r]
        gl = DEGAMMA_12B_LUT[g]
        bl = DEGAMMA_12B_LUT[b]

        sr = qmat[0][0] * rl + qmat[0][1] * gl + qmat[0][2] * bl + (off12[0] << 12) + 2048
        sg = qmat[1][0] * rl + qmat[1][1] * gl + qmat[1][2] * bl + (off12[1] << 12) + 2048
        sb = qmat[2][0] * rl + qmat[2][1] * gl + qmat[2][2] * bl + (off12[2] << 12) + 2048

        ro12 = clamp_u12(sr >> 12)
        go12 = clamp_u12(sg >> 12)
        bo12 = clamp_u12(sb >> 12)

        out.append((GAMMA_12B_LUT[ro12], GAMMA_12B_LUT[go12], GAMMA_12B_LUT[bo12]))
    return out


def compile_12b_sim(project_dir: Path) -> Path:
    iverilog = find_tool("iverilog")
    vvp_path = project_dir / "sim" / "isp12b_image_sim.vvp"
    cmd = [
        iverilog,
        "-g2005",
        "-o",
        str(vvp_path),
        str(project_dir / "src" / "lut_srgb_degamma_12b.v"),
        str(project_dir / "src" / "lut_srgb_gamma_12b.v"),
        str(project_dir / "src" / "color_correction_core_12b.v"),
        str(project_dir / "src" / "awb_robust_gray_world.v"),
        str(project_dir / "src" / "isp_awb_pipeline_12b.v"),
        str(project_dir / "tb" / "tb_isp_12b_image_sim.v"),
    ]
    res = subprocess.run(cmd, cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"iverilog failed:\n{res.stderr}")
    return vvp_path


def run_12b_hw(
    project_dir: Path,
    vvp_path: Path,
    width: int,
    height: int,
    qmat: List[List[int]],
    off: Offset3,
    input_pixels: List[Pixel],
) -> Tuple[List[Pixel], int]:
    vvp = find_tool("vvp")
    cfg_lines = [
        f"{width} {height} 0 1 1",
        f"{qmat[0][0]} {qmat[0][1]} {qmat[0][2]}",
        f"{qmat[1][0]} {qmat[1][1]} {qmat[1][2]}",
        f"{qmat[2][0]} {qmat[2][1]} {qmat[2][2]}",
        f"{off[0]} {off[1]} {off[2]}",
    ]
    (project_dir / "sim" / "isp12b_cfg.txt").write_text("\n".join(cfg_lines) + "\n", encoding="ascii")

    res = subprocess.run([vvp, str(vvp_path)], cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0 or "SIM_OK" not in res.stdout:
        raise RuntimeError(f"vvp failed:\n{res.stdout}\n{res.stderr}")

    out_lines = (project_dir / "sim" / "isp12b_output_pixels.hex").read_text(encoding="ascii").splitlines()
    rtl_pixels: List[Pixel] = []
    for line in out_lines:
        val = int(line.strip(), 16)
        rtl_pixels.append(((val >> 16) & 0xFF, (val >> 8) & 0xFF, val & 0xFF))

    if len(rtl_pixels) != len(input_pixels):
        raise RuntimeError(f"Pixel count mismatch: expected {len(input_pixels)}, got {len(rtl_pixels)}")

    fixed_ref = fixed_isp_12b_model(input_pixels, qmat, off)
    mismatches = sum(1 for a, b in zip(fixed_ref, rtl_pixels) if a != b)
    return rtl_pixels, mismatches


def run_preset(
    project_dir: Path,
    vvp_12b: Path,
    preset_name: str,
    width: int,
    height: int,
    input_pixels: List[Pixel],
    results_dir: Path,
) -> Dict[str, object]:
    desc, mat, off = img_exp.PRESETS[preset_name]
    qmat = [[img_exp.float_to_q4_12(v) for v in row] for row in mat]

    # Reference 8-bit models (exact match to 8-bit RTL)
    srgb8 = isp8_exp.fixed_isp_model(input_pixels, qmat, off, False, False)
    lin8 = isp8_exp.fixed_isp_model(input_pixels, qmat, off, True, True)

    # 12-bit RTL execution
    lin12_rtl, mismatches = run_12b_hw(project_dir, vvp_12b, width, height, qmat, off, input_pixels)

    # Ideal Float64 Linear-Light reference
    ref = isp8_exp.golden_linear_float_model(input_pixels, mat, off)
    mae_srgb8, _, _, psnr_srgb8 = img_exp.compute_metrics(ref, srgb8)
    mae_lin8, _, _, psnr_lin8 = img_exp.compute_metrics(ref, lin8)
    mae_lin12, _, _, psnr_lin12 = img_exp.compute_metrics(ref, lin12_rtl)

    cmp_png = results_dir / f"isp12b_{preset_name}_compare.png"
    cw, ch, cmp_pixels = isp8_exp.make_three_panel(width, height, input_pixels, lin8, lin12_rtl)
    img_exp.write_png(cmp_png, cw, ch, cmp_pixels)

    return {
        "preset": preset_name,
        "desc": desc,
        "mismatches": mismatches,
        "psnr_srgb8": psnr_srgb8,
        "mae_srgb8": mae_srgb8,
        "psnr_lin8": psnr_lin8,
        "mae_lin8": mae_lin8,
        "psnr_lin12": psnr_lin12,
        "mae_lin12": mae_lin12,
        "cmp_png": cmp_png,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="12-bit vs 8-bit Linear-Light ISP comparison.")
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

    hex_path = sim_dir / "isp12b_input_pixels.hex"
    with hex_path.open("w", encoding="ascii") as f:
        for r, g, b in input_pixels:
            f.write(f"{r:02x}{g:02x}{b:02x}\n")

    vvp_12b = compile_12b_sim(project_dir)
    preset_list = ISP_PRESETS if args.preset == "all" else [args.preset]

    print("\n" + "=" * 124)
    print(
        f"{'Preset':<16} | {'BitExact':<8} | {'8b sRGB CCM':<21} | "
        f"{'8b Linear ISP':<21} | {'12b Linear ISP':<21} | Output"
    )
    print("-" * 124)

    all_exact = True
    for name in preset_list:
        r = run_preset(project_dir, vvp_12b, name, width, height, input_pixels, results_dir)
        exact_str = "PASS (0)" if r["mismatches"] == 0 else f"FAIL ({r['mismatches']})"
        if r["mismatches"] != 0:
            all_exact = False
        s8 = f"{r['psnr_srgb8']:5.2f} dB (MAE {r['mae_srgb8']:.2f})"
        l8 = f"{r['psnr_lin8']:5.2f} dB (MAE {r['mae_lin8']:.2f})"
        l12 = f"{r['psnr_lin12']:5.2f} dB (MAE {r['mae_lin12']:.2f})"
        print(f"{name:<16} | {exact_str:<8} | {s8:<21} | {l8:<21} | {l12:<21} | {r['cmp_png'].name}")

    print("=" * 124)
    print(f"3-panel PNGs (Original | 8-bit Linear ISP | 12-bit Linear ISP) saved in: {results_dir}")
    return 0 if all_exact else 1


if __name__ == "__main__":
    sys.exit(main())
