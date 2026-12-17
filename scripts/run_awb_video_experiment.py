#!/usr/bin/env python3
"""
Dynamic-Lighting Real-Video Robust AWB + Temporal IIR Demo for isp_awb_pipeline_12b.v.

Applies synthetic time-varying physical illuminants in linear light:
  - Frames  0..19: Warm Tungsten     (1.35, 1.00, 0.70)
  - Frames 20..39: Cool Shade        (0.75, 1.00, 1.35)
  - Frames 40..59: Green Fluorescent (0.85, 1.28, 0.88)

Runs tb/tb_awb_video_sim.v (en_filter=1, iir_shift=2, alpha=1/4), verifies
bit-exact output pixels and per-frame hardware gains against the exact Python
12-bit Robust AWB + IIR model, and renders a 3-panel MP4 + GIF comparison.

Usage (from DoAnMonHoc/ with CV .venv Python):
  python scripts/run_awb_video_experiment.py
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
FALLBACK_IVERILOG_BIN = Path(r"D:\Tool\IcarusVerilog\iverilog\bin")


def find_tool(name: str) -> str:
    found = shutil.which(name)
    if found:
        return found
    candidate = FALLBACK_IVERILOG_BIN / f"{name}.exe"
    if candidate.exists():
        return str(candidate)
    sys.exit(f"ERROR: cannot find '{name}' (add Icarus Verilog to PATH).")


def build_luts():
    u = np.arange(256, dtype=np.float64) / 255.0
    lin = np.where(u <= 0.04045, u / 12.92, ((u + 0.055) / 1.055) ** 2.4)
    degamma_12b = np.clip(np.rint(lin * 4095.0), 0, 4095).astype(np.int64)

    v = np.arange(4096, dtype=np.float64) / 4095.0
    srgb = np.where(v <= 0.0031308, 12.92 * v, 1.055 * (v ** (1.0 / 2.4)) - 0.055)
    gamma_12b = np.clip(np.rint(srgb * 255.0), 0, 255).astype(np.uint8)
    return degamma_12b, gamma_12b


DEGAMMA_12B, GAMMA_12B = build_luts()


def read_frames(path: Path, width: int, height: int, max_frames: int) -> np.ndarray:
    cap = cv2.VideoCapture(str(path))
    if not cap.isOpened():
        sys.exit(f"ERROR: cannot open video {path}")
    frames = []
    while len(frames) < max_frames:
        ok, bgr = cap.read()
        if not ok:
            break
        rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
        frames.append(cv2.resize(rgb, (width, height), interpolation=cv2.INTER_AREA))
    cap.release()
    if len(frames) < max_frames:
        sys.exit(f"ERROR: expected {max_frames} frames, only read {len(frames)}.")
    return np.stack(frames).astype(np.uint8)


def lighting_for_frame(f: int) -> tuple[str, tuple[float, float, float]]:
    if f < 20:
        return "Warm Tungsten", (1.35, 1.00, 0.70)
    if f < 40:
        return "Cool Shade", (0.75, 1.00, 1.35)
    return "Green Fluorescent", (0.85, 1.28, 0.88)


def apply_dynamic_cast(clean_frames: np.ndarray) -> np.ndarray:
    """Apply physical illuminant cast in linear sRGB space."""
    n = clean_frames.shape[0]
    cast_frames = np.empty_like(clean_frames)
    for f in range(n):
        _, gains = lighting_for_frame(f)
        u = clean_frames[f].astype(np.float64) / 255.0
        lin = np.where(u <= 0.04045, u / 12.92, ((u + 0.055) / 1.055) ** 2.4)
        lin_cast = np.clip(lin * np.array(gains, dtype=np.float64), 0.0, 1.0)
        srgb = np.where(lin_cast <= 0.0031308, 12.92 * lin_cast, 1.055 * (lin_cast ** (1.0 / 2.4)) - 0.055)
        cast_frames[f] = np.clip(np.rint(srgb * 255.0), 0, 255).astype(np.uint8)
    return cast_frames


def apply_iir_py(prev_g: int, raw_g: int, iir_shift: int) -> int:
    if iir_shift == 0:
        return raw_g
    if iir_shift == 1:
        return (prev_g + raw_g + 1) >> 1
    if iir_shift == 2:
        return ((prev_g << 2) - prev_g + raw_g + 2) >> 2
    return ((prev_g << 3) - prev_g + raw_g + 4) >> 3


def python_awb_model(cast_frames: np.ndarray, en_filter: int, iir_shift: int):
    """Bit-exact Python model matching isp_awb_pipeline_12b.v."""
    n = cast_frames.shape[0]
    gains = [4096, 4096, 4096]
    exp_frames = np.empty_like(cast_frames)
    exp_gains = []

    for f in range(n):
        fr = cast_frames[f]
        rl = DEGAMMA_12B[fr[:, :, 0]]
        gl = DEGAMMA_12B[fr[:, :, 1]]
        bl = DEGAMMA_12B[fr[:, :, 2]]

        # Core 12-bit diagonal AWB gain application using active gains from previous frame
        ro12 = np.clip((rl * gains[0] + 2048) >> 12, 0, 4095)
        go12 = np.clip((gl * gains[1] + 2048) >> 12, 0, 4095)
        bo12 = np.clip((bl * gains[2] + 2048) >> 12, 0, 4095)

        exp_frames[f, :, :, 0] = GAMMA_12B[ro12]
        exp_frames[f, :, :, 1] = GAMMA_12B[go12]
        exp_frames[f, :, :, 2] = GAMMA_12B[bo12]

        # Side-tap Robust Gray World stats on post-Degamma 12-bit stream
        if en_filter:
            max_rgb = np.maximum(np.maximum(rl, gl), bl)
            min_rgb = np.minimum(np.minimum(rl, gl), bl)
            chroma = max_rgb - min_rgb
            sat_limit = (max_rgb >> 1) + (max_rgb >> 2)
            mask = (max_rgb >= 64) & (max_rgb <= 3900) & (chroma <= sat_limit)
        else:
            mask = np.ones(rl.shape, dtype=bool)

        cnt = int(np.count_nonzero(mask))
        if cnt > 0:
            sr = int(rl[mask].sum())
            sg = int(gl[mask].sum())
            sb = int(bl[mask].sum())
            tot = sr + sg + sb
            new_gains = []
            for ch_idx, sc in enumerate((sr, sg, sb)):
                if sc == 0 or tot == 0:
                    raw = 4096
                elif tot >= 2 * (3 * sc):
                    raw = 8192
                elif 2 * tot <= (3 * sc):
                    raw = 2048
                else:
                    raw = (tot << 12) // (3 * sc)
                new_gains.append(apply_iir_py(gains[ch_idx], raw, iir_shift))
            gains = new_gains
        exp_gains.append((f, cnt, gains[0], gains[1], gains[2]))

    return exp_frames, exp_gains


def run_simulation(cast_frames: np.ndarray, en_filter: int, iir_shift: int) -> tuple[np.ndarray, list]:
    sim_dir = ROOT / "sim"
    n, h, w, _ = cast_frames.shape
    (sim_dir / "awb_video_input.bin").write_bytes(cast_frames.tobytes())
    (sim_dir / "awb_video_cfg.txt").write_text(f"{w} {h} {n} {en_filter} {iir_shift}\n", encoding="ascii")

    iverilog, vvp = find_tool("iverilog"), find_tool("vvp")
    vvp_file = sim_dir / "awb_video_sim.vvp"
    cmd = [
        iverilog,
        "-g2005",
        "-o",
        str(vvp_file),
        "src/lut_srgb_degamma_12b.v",
        "src/lut_srgb_gamma_12b.v",
        "src/color_correction_core_12b.v",
        "src/awb_robust_gray_world.v",
        "src/isp_awb_pipeline_12b.v",
        "tb/tb_awb_video_sim.v",
    ]
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"iverilog failed:\n{r.stdout}\n{r.stderr}")

    r = subprocess.run([vvp, str(vvp_file)], cwd=ROOT, capture_output=True, text=True)
    print(r.stdout.strip())
    if r.returncode != 0 or "SIM_OK" not in r.stdout:
        sys.exit(f"Simulation failed:\n{r.stderr}")

    raw = bytes.fromhex((sim_dir / "awb_video_output.hex").read_text(encoding="ascii").replace("\n", ""))
    if len(raw) != n * h * w * 3:
        sys.exit(f"ERROR: output size {len(raw)} != expected {n * h * w * 3}")
    rtl_frames = np.frombuffer(raw, dtype=np.uint8).reshape(n, h, w, 3)

    rtl_gains = []
    for line in (sim_dir / "awb_video_gains.txt").read_text(encoding="ascii").splitlines():
        parts = [int(x) for x in line.strip().split()]
        if parts:
            rtl_gains.append(tuple(parts))
    return rtl_frames, rtl_gains


def banner(width: int, text_left: str, text_right: str, height: int = 28) -> np.ndarray:
    bar = np.full((height, width, 3), 24, dtype=np.uint8)
    cv2.putText(bar, text_left, (6, height - 9), cv2.FONT_HERSHEY_SIMPLEX, 0.43, (255, 255, 255), 1, cv2.LINE_AA)
    (tw, _), _ = cv2.getTextSize(text_right, cv2.FONT_HERSHEY_SIMPLEX, 0.43, 1)
    cv2.putText(bar, text_right, (width - tw - 6, height - 9), cv2.FONT_HERSHEY_SIMPLEX, 0.43, (120, 255, 120), 1, cv2.LINE_AA)
    return bar


def render(clean_frames, cast_frames, rtl_frames, rtl_gains, mp4: Path, gif: Path, fps: float) -> None:
    n, h, w, _ = clean_frames.shape
    mp4.parent.mkdir(parents=True, exist_ok=True)
    writer = cv2.VideoWriter(str(mp4), cv2.VideoWriter_fourcc(*"mp4v"), fps, (w * 3, h + 28))
    if not writer.isOpened():
        sys.exit("ERROR: cv2.VideoWriter could not open output mp4.")

    gif_frames = []
    for f in range(n):
        light_name, _ = lighting_for_frame(f)
        # Active gains applied during frame f (initial 4096 for f=0, else frame f-1 computed gains)
        if f == 0:
            gr, gg, gb = 4096, 4096, 4096
        else:
            _, _, gr, gg, gb = rtl_gains[f - 1]
        side = np.concatenate([clean_frames[f], cast_frames[f], rtl_frames[f]], axis=1)
        left = f"Clean | Cast: {light_name} | 12b HW Robust AWB+IIR"
        right = f"f{f:02d}  Gains=({gr/4096:.2f},{gg/4096:.2f},{gb/4096:.2f})"
        canvas = np.concatenate([banner(w * 3, left, right), side], axis=0)
        writer.write(cv2.cvtColor(canvas, cv2.COLOR_RGB2BGR))
        gif_frames.append(Image.fromarray(canvas))
    writer.release()

    gif_frames[0].save(
        gif,
        save_all=True,
        append_images=gif_frames[1:],
        duration=int(1000 / fps),
        loop=0,
        optimize=False,
    )


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--input", default=str(ROOT / "sim" / "sample_video.mp4"))
    ap.add_argument("--width", type=int, default=240)
    ap.add_argument("--height", type=int, default=136)
    ap.add_argument("--max-frames", type=int, default=60)
    ap.add_argument("--en-filter", type=int, default=1)
    ap.add_argument("--iir-shift", type=int, default=2)
    ap.add_argument("--fps", type=float, default=15.0)
    ap.add_argument("--output-mp4", default=str(ROOT / "sim" / "results" / "awb_video_demo_compare.mp4"))
    ap.add_argument("--output-gif", default=str(ROOT / "sim" / "results" / "awb_video_demo_compare.gif"))
    args = ap.parse_args()

    clean_frames = read_frames(Path(args.input), args.width, args.height, args.max_frames)
    cast_frames = apply_dynamic_cast(clean_frames)

    rtl_frames, rtl_gains = run_simulation(cast_frames, args.en_filter, args.iir_shift)
    exp_frames, exp_gains = python_awb_model(cast_frames, args.en_filter, args.iir_shift)

    pix_mismatch = int(np.count_nonzero(rtl_frames != exp_frames))
    gain_mismatch = sum(1 for a, b in zip(rtl_gains, exp_gains) if a != b)

    print(f"\nDynamic-Lighting AWB Summary ({args.max_frames} frames, filter={args.en_filter}, iir_shift={args.iir_shift}):")
    print(f"  Pixel bit-exact mismatches : {pix_mismatch}")
    print(f"  Gain  bit-exact mismatches : {gain_mismatch}")
    for sample_f in (0, 5, 19, 20, 25, 39, 40, 45, 59):
        if sample_f < len(rtl_gains):
            f_idx, cnt, gr, gg, gb = rtl_gains[sample_f]
            lname, _ = lighting_for_frame(sample_f)
            print(f"  Frame {f_idx:02d} [{lname:<17}] valid_cnt={cnt:5d} -> gains=({gr}, {gg}, {gb}) = ({gr/4096:.3f}, {gg/4096:.3f}, {gb/4096:.3f})")

    if pix_mismatch != 0 or gain_mismatch != 0:
        sys.exit("FAIL: Bit-exact mismatch detected!")

    render(clean_frames, cast_frames, rtl_frames, rtl_gains, Path(args.output_mp4), Path(args.output_gif), args.fps)
    print(f"PASS (0 mismatches). MP4: {args.output_mp4} | GIF: {args.output_gif}")


if __name__ == "__main__":
    main()
