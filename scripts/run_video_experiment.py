#!/usr/bin/env python3
"""
Real-video experiment for color_correction_avalon.v (Avalon-MM + shadow registers).

Pipeline:
  1. Read a video with OpenCV, resize, take up to --max-frames frames.
  2. Export raw RGB888 frames (sim/input_video.bin) + preset schedule (sim/video_cfg.txt).
  3. Run tb/tb_video_sim.v with Icarus Verilog. The testbench changes presets through
     the Avalon-MM bus in the middle of a frame; they must only take effect at vsync.
  4. Verify the RTL output against the exact Q4.12 model (bit-exact) and a float64
     reference (MAE / MaxErr / PSNR), per preset segment.
  5. Write a side-by-side comparison video (.mp4) and animated .gif.

Usage (from DoAnMonHoc/), using an environment that has opencv-python, numpy, Pillow:
  python scripts/run_video_experiment.py --input sim/sample_video.mp4
  python scripts/run_video_experiment.py --input clip.mp4 --mode vivid --max-frames 60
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

IDENTITY = ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))

# name -> (matrix, offset, bypass)
PRESETS = {
    "original": (IDENTITY, (0, 0, 0), 1),
    "white_balance": (((0.90, 0.00, 0.00), (0.00, 1.00, 0.00), (0.00, 0.00, 1.25)), (0, 0, 0), 0),
    "vivid": (((1.30, -0.20, -0.10), (-0.15, 1.25, -0.10), (-0.10, -0.20, 1.30)), (0, 0, 0), 0),
    "sepia": (((0.393, 0.769, 0.189), (0.349, 0.686, 0.168), (0.272, 0.534, 0.131)), (0, 0, 0), 0),
    "grayscale": (((0.299, 0.587, 0.114),) * 3, (0, 0, 0), 0),
    "bright_contrast": (((1.15, 0.0, 0.0), (0.0, 1.15, 0.0), (0.0, 0.0, 1.15)), (15, 15, 15), 0),
}
DEMO_ORDER = ["original", "white_balance", "vivid", "sepia", "bright_contrast"]


def find_tool(name: str) -> str:
    found = shutil.which(name)
    if found:
        return found
    candidate = FALLBACK_IVERILOG_BIN / f"{name}.exe"
    if candidate.exists():
        return str(candidate)
    sys.exit(f"ERROR: cannot find '{name}' (add Icarus Verilog to PATH).")


def quantize(matrix) -> np.ndarray:
    return np.array([[int(round(v * 4096)) for v in row] for row in matrix], dtype=np.int64)


def read_frames(path: Path, width: int, height: int, skip: int, max_frames: int) -> np.ndarray:
    cap = cv2.VideoCapture(str(path))
    if not cap.isOpened():
        sys.exit(f"ERROR: cannot open video {path}")
    frames = []
    idx = 0
    while len(frames) < max_frames:
        ok, bgr = cap.read()
        if not ok:
            break
        if idx >= skip:
            rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
            frames.append(cv2.resize(rgb, (width, height), interpolation=cv2.INTER_AREA))
        idx += 1
    cap.release()
    if not frames:
        sys.exit("ERROR: no frames read from video.")
    return np.stack(frames).astype(np.uint8)


def build_schedule(mode: str, num_frames: int):
    """Return list of (start_frame, preset_name)."""
    if mode != "demo":
        return [(0, mode)]
    n = len(DEMO_ORDER)
    seg = max(1, num_frames // n)
    return [(i * seg, name) for i, name in enumerate(DEMO_ORDER) if i * seg < num_frames]


def write_inputs(frames: np.ndarray, schedule, sim_dir: Path) -> None:
    n, h, w, _ = frames.shape
    (sim_dir / "input_video.bin").write_bytes(frames.tobytes())
    lines = [f"{w} {h} {n} {len(schedule)}"]
    for start, name in schedule:
        matrix, offset, bypass = PRESETS[name]
        q = quantize(matrix).flatten().tolist()
        lines.append(" ".join(str(v) for v in [start, bypass, *q, *offset]))
    (sim_dir / "video_cfg.txt").write_text("\n".join(lines) + "\n")


def run_simulation() -> None:
    iverilog, vvp = find_tool("iverilog"), find_tool("vvp")
    vvp_file = "sim/video_sim.vvp"
    cmd = [iverilog, "-o", vvp_file, "src/color_correction_core.v",
           "src/color_correction_avalon.v", "tb/tb_video_sim.v"]
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"iverilog failed:\n{r.stdout}\n{r.stderr}")
    r = subprocess.run([vvp, vvp_file], cwd=ROOT, capture_output=True, text=True)
    print(r.stdout.strip())
    if r.returncode != 0 or "SIM_OK" not in r.stdout:
        sys.exit(f"Simulation failed:\n{r.stderr}")


def model_fixed(frame: np.ndarray, name: str) -> np.ndarray:
    matrix, offset, bypass = PRESETS[name]
    if bypass:
        return frame.copy()
    c = quantize(matrix)
    px = frame.astype(np.int64)
    acc = px @ c.T + (np.array(offset, dtype=np.int64) << 12) + 2048
    return np.clip(acc >> 12, 0, 255).astype(np.uint8)


def model_float(frame: np.ndarray, name: str) -> np.ndarray:
    matrix, offset, bypass = PRESETS[name]
    if bypass:
        return frame.copy()
    out = frame.astype(np.float64) @ np.array(matrix).T + np.array(offset, dtype=np.float64)
    return np.clip(np.rint(out), 0, 255).astype(np.uint8)


def psnr(a: np.ndarray, b: np.ndarray) -> float:
    mse = np.mean((a.astype(np.float64) - b.astype(np.float64)) ** 2)
    return 99.0 if mse == 0 else 10.0 * np.log10(255.0 ** 2 / mse)


def preset_for_frame(schedule, f: int) -> str:
    name = schedule[0][1]
    for start, n in schedule:
        if f >= start:
            name = n
    return name


def verify(frames, out_frames, schedule):
    n = frames.shape[0]
    seg_bounds = [s for s, _ in schedule] + [n]
    rows = []
    total_bad = 0
    per_frame_psnr = np.zeros(n)
    for i, (start, name) in enumerate(schedule):
        end = seg_bounds[i + 1]
        bad, maes, maxes, psnrs = 0, [], [], []
        for f in range(start, end):
            exp_fixed = model_fixed(frames[f], name)
            exp_float = model_float(frames[f], name)
            bad += int(np.count_nonzero(exp_fixed != out_frames[f]))
            diff = np.abs(out_frames[f].astype(np.int32) - exp_float.astype(np.int32))
            maes.append(diff.mean())
            maxes.append(diff.max())
            per_frame_psnr[f] = psnr(out_frames[f], exp_float)
            psnrs.append(per_frame_psnr[f])
        total_bad += bad
        rows.append((name, start, end - 1, bad, float(np.mean(maes)), int(max(maxes)), float(np.mean(psnrs))))
    return rows, total_bad, per_frame_psnr


def banner(width: int, text_left: str, text_right: str, height: int = 28) -> np.ndarray:
    bar = np.full((height, width, 3), 24, dtype=np.uint8)
    cv2.putText(bar, text_left, (6, height - 9), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (255, 255, 255), 1, cv2.LINE_AA)
    (tw, _), _ = cv2.getTextSize(text_right, cv2.FONT_HERSHEY_SIMPLEX, 0.45, 1)
    cv2.putText(bar, text_right, (width - tw - 6, height - 9), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (120, 255, 120), 1, cv2.LINE_AA)
    return bar


def render(frames, out_frames, schedule, per_frame_psnr, mp4: Path, gif: Path | None, fps: float):
    n, h, w, _ = frames.shape
    starts = {s for s, _ in schedule}
    mp4.parent.mkdir(parents=True, exist_ok=True)
    writer = cv2.VideoWriter(str(mp4), cv2.VideoWriter_fourcc(*"mp4v"), fps, (w * 2, h + 28))
    if not writer.isOpened():
        sys.exit("ERROR: cv2.VideoWriter could not open output mp4.")
    gif_frames = []
    for f in range(n):
        name = preset_for_frame(schedule, f)
        side = np.concatenate([frames[f], out_frames[f]], axis=1)
        flag = "  VSYNC SWITCH" if (f in starts and f > 0) else ""
        left = f"Original | RTL: {name}{flag}"
        right = f"frame {f}  PSNR {per_frame_psnr[f]:.1f} dB"
        canvas = np.concatenate([banner(w * 2, left, right), side], axis=0)
        writer.write(cv2.cvtColor(canvas, cv2.COLOR_RGB2BGR))
        gif_frames.append(Image.fromarray(canvas))
    writer.release()
    if gif is not None:
        gif.parent.mkdir(parents=True, exist_ok=True)
        gif_frames[0].save(gif, save_all=True, append_images=gif_frames[1:],
                           duration=int(1000 / fps), loop=0, optimize=False)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--input", default=str(ROOT / "sim" / "sample_video.mp4"))
    ap.add_argument("--width", type=int, default=240)
    ap.add_argument("--height", type=int, default=136)
    ap.add_argument("--max-frames", type=int, default=75)
    ap.add_argument("--skip-frames", type=int, default=0)
    ap.add_argument("--mode", default="demo", choices=["demo", *PRESETS.keys()])
    ap.add_argument("--output-mp4", default=str(ROOT / "sim" / "results" / "video_demo_compare.mp4"))
    ap.add_argument("--output-gif", default=str(ROOT / "sim" / "results" / "video_demo_compare.gif"))
    ap.add_argument("--no-gif", action="store_true")
    ap.add_argument("--fps", type=float, default=15.0)
    args = ap.parse_args()

    sim_dir = ROOT / "sim"
    sim_dir.mkdir(exist_ok=True)

    frames = read_frames(Path(args.input), args.width, args.height, args.skip_frames, args.max_frames)
    n, h, w, _ = frames.shape
    print(f"Read {n} frames {w}x{h} from {args.input}")
    schedule = build_schedule(args.mode, n)

    write_inputs(frames, schedule, sim_dir)
    run_simulation()

    raw = bytes.fromhex((sim_dir / "output_video.hex").read_text().replace("\n", ""))
    if len(raw) != n * h * w * 3:
        sys.exit(f"ERROR: output size {len(raw)} != expected {n * h * w * 3}")
    out_frames = np.frombuffer(raw, dtype=np.uint8).reshape(n, h, w, 3)

    rows, total_bad, per_frame_psnr = verify(frames, out_frames, schedule)
    print(f"\n{'Preset':<16}{'Frames':<10}{'BitMismatch':>12}{'MAE':>8}{'MaxErr':>8}{'PSNR(dB)':>10}")
    for name, s, e, bad, mae, mx, ps in rows:
        print(f"{name:<16}{f'{s}-{e}':<10}{bad:>12}{mae:>8.3f}{mx:>8}{ps:>10.2f}")
    print(f"\nTotal bit-exact mismatches vs Q4.12 model: {total_bad}  ->  {'PASS' if total_bad == 0 else 'FAIL'}")

    gif_path = None if args.no_gif else Path(args.output_gif)
    render(frames, out_frames, schedule, per_frame_psnr, Path(args.output_mp4), gif_path, args.fps)
    print(f"MP4: {args.output_mp4}")
    if gif_path:
        print(f"GIF: {gif_path}")
    if total_bad:
        sys.exit(1)


if __name__ == "__main__":
    main()
