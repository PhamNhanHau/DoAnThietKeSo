#!/usr/bin/env python3
"""
End-to-end real-image experiment for color_correction_core.v (Method 1 — No FPGA required).

Pipeline:
  1. Load an input image (.bmp, .ppm, or .png/.jpg if Pillow is installed) OR
     generate a built-in Macbeth-style ColorChecker + Gradient test image.
  2. Export pixels to sim/input_pixels.hex and Q4.12 config to sim/img_cfg.txt.
  3. Compile & run tb/tb_image_sim.v + src/color_correction_core.v using Icarus Verilog.
  4. Read hardware output sim/output_pixels.hex -> save output PNG & side-by-side comparison PNG.
  5. Compare Verilog RTL output against:
       - Exact Q4.12 fixed-point model (bit-exact verification)
       - Float64 Golden Reference (MAE, Max Error, PSNR in dB)

Usage (from DoAnMonHoc/):
  python scripts/run_image_experiment.py --preset all
  python scripts/run_image_experiment.py --preset vivid
  python scripts/run_image_experiment.py --input my_photo.bmp --preset white_balance
"""

from __future__ import annotations

import argparse
import math
import struct
import subprocess
import sys
import zlib
from pathlib import Path
from typing import Dict, List, Tuple

Pixel = Tuple[int, int, int]
Matrix3x3 = Tuple[Tuple[float, float, float], Tuple[float, float, float], Tuple[float, float, float]]
Offset3 = Tuple[int, int, int]

PRESETS: Dict[str, Tuple[str, Matrix3x3, Offset3]] = {
    "white_balance": (
        "Can bang trang (khu am vang)",
        (
            (0.90, 0.00, 0.00),
            (0.00, 1.00, 0.00),
            (0.00, 0.00, 1.25),
        ),
        (0, 0, 0),
    ),
    "vivid": (
        "Tang do bao hoa mau (3x3 Saturation Boost)",
        (
            (1.30, -0.20, -0.10),
            (-0.15, 1.25, -0.10),
            (-0.10, -0.20, 1.30),
        ),
        (0, 0, 0),
    ),
    "sepia": (
        "Hieu ung co dien Sepia (3x3 Full CCM)",
        (
            (0.393, 0.769, 0.189),
            (0.349, 0.686, 0.168),
            (0.272, 0.534, 0.131),
        ),
        (0, 0, 0),
    ),
    "grayscale": (
        "Anh xam chuan ITU-R BT.601",
        (
            (0.299, 0.587, 0.114),
            (0.299, 0.587, 0.114),
            (0.299, 0.587, 0.114),
        ),
        (0, 0, 0),
    ),
    "bright_contrast": (
        "Tang sang & tuong phan (Gain=1.15, Offset=+15)",
        (
            (1.15, 0.00, 0.00),
            (0.00, 1.15, 0.00),
            (0.00, 0.00, 1.15),
        ),
        (15, 15, 15),
    ),
}


# -----------------------------------------------------------------------------
# Pure-Python PNG writer & BMP/PPM reader (zero external dependencies)
# -----------------------------------------------------------------------------
def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def write_png(path: Path, width: int, height: int, pixels: List[Pixel]) -> None:
    """Write an RGB888 PNG file using only Python standard library."""
    raw = bytearray()
    idx = 0
    for _ in range(height):
        raw.append(0)  # Filter type 0 (None)
        for _ in range(width):
            r, g, b = pixels[idx]
            raw.append(r)
            raw.append(g)
            raw.append(b)
            idx += 1

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png_bytes = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(bytes(raw), level=6))
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png_bytes)


def read_ppm(path: Path) -> Tuple[int, int, List[Pixel]]:
    """Read binary P6 or ASCII P3 PPM image."""
    data = path.read_bytes()
    if data[:2] not in (b"P6", b"P3"):
        raise ValueError("Unsupported PPM format (expected P6 or P3).")

    magic = data[:2].decode("ascii")
    pos = 2
    tokens: List[bytes] = []
    while len(tokens) < 3:
        while pos < len(data) and data[pos] in b" \t\r\n":
            pos += 1
        if data[pos : pos + 1] == b"#":
            while pos < len(data) and data[pos : pos + 1] != b"\n":
                pos += 1
            continue
        start = pos
        while pos < len(data) and data[pos] not in b" \t\r\n":
            pos += 1
        tokens.append(data[start:pos])

    width, height, maxval = int(tokens[0]), int(tokens[1]), int(tokens[2])
    if maxval != 255:
        raise ValueError(f"Expected PPM maxval 255, got {maxval}")

    pos += 1  # single whitespace after header
    pixels: List[Pixel] = []
    if magic == "P6":
        for i in range(0, width * height * 3, 3):
            pixels.append((data[pos + i], data[pos + i + 1], data[pos + i + 2]))
    else:
        nums = [int(x) for x in data[pos:].split()]
        for i in range(0, width * height * 3, 3):
            pixels.append((nums[i], nums[i + 1], nums[i + 2]))
    return width, height, pixels


def read_bmp_24(path: Path) -> Tuple[int, int, List[Pixel]]:
    """Read uncompressed 24-bit RGB BMP image."""
    data = path.read_bytes()
    if data[:2] != b"BM":
        raise ValueError("Not a valid BMP file.")
    pixel_offset = struct.unpack_from("<I", data, 10)[0]
    width, height_raw = struct.unpack_from("<ii", data, 18)
    bpp = struct.unpack_from("<H", data, 28)[0]
    compression = struct.unpack_from("<I", data, 30)[0]
    if bpp != 24 or compression != 0:
        raise ValueError("Only uncompressed 24-bit BMP is supported without Pillow.")

    top_down = height_raw < 0
    height = abs(height_raw)
    row_stride = (width * 3 + 3) & ~3
    rows: List[List[Pixel]] = []
    for y in range(height):
        base = pixel_offset + y * row_stride
        row: List[Pixel] = []
        for x in range(width):
            b = data[base + x * 3]
            g = data[base + x * 3 + 1]
            r = data[base + x * 3 + 2]
            row.append((r, g, b))
        rows.append(row)

    if not top_down:
        rows.reverse()

    pixels = [px for row in rows for px in row]
    return width, height, pixels


def load_image(path: Path) -> Tuple[int, int, List[Pixel]]:
    suffix = path.suffix.lower()
    if suffix == ".ppm":
        return read_ppm(path)
    if suffix == ".bmp":
        return read_bmp_24(path)

    try:
        from PIL import Image  # type: ignore

        img = Image.open(path).convert("RGB")
        w, h = img.size
        return w, h, list(img.getdata())
    except ImportError as exc:
        raise RuntimeError(
            f"De doc file {suffix}, hay cai Pillow (`pip install pillow`) hoac dung file .bmp / .ppm."
        ) from exc


def generate_colorchecker_image(width: int = 160, height: int = 120) -> Tuple[int, int, List[Pixel]]:
    """Generate a rich 24-patch Macbeth ColorChecker + smooth RGB gradient test image."""
    # Standard 24-patch Macbeth ColorChecker (6 cols x 4 rows) with slight warm camera tint
    patches: List[Pixel] = [
        # Row 1: natural / skin / sky / foliage
        (115, 82, 68), (194, 150, 130), (98, 122, 157), (87, 108, 67), (133, 128, 177), (103, 189, 170),
        # Row 2: vibrant mid-tones
        (214, 126, 44), (80, 91, 166), (193, 90, 99), (94, 60, 108), (157, 188, 64), (224, 163, 46),
        # Row 3: primary & secondary colors
        (56, 61, 150), (70, 148, 73), (175, 54, 60), (231, 199, 31), (187, 86, 149), (8, 133, 161),
        # Row 4: neutral grayscale ramp
        (243, 243, 242), (200, 200, 200), (160, 160, 160), (122, 122, 121), (85, 85, 85), (52, 52, 52),
    ]

    # Top 80% = ColorChecker (4 rows x 6 cols), Bottom 20% = smooth rainbow gradient
    grid_h = int(height * 0.80)
    pixels: List[Pixel] = []

    for y in range(height):
        for x in range(width):
            if y < grid_h:
                col = min(5, (x * 6) // width)
                row = min(3, (y * 4) // grid_h)
                # Thin dark border around each patch
                cell_x = (x * 6) % width
                cell_y = (y * 4) % grid_h
                if cell_x < 4 or cell_y < 4 or x >= width - 2 or y >= grid_h - 2:
                    pixels.append((28, 28, 28))
                else:
                    r, g, b = patches[row * 6 + col]
                    # Simulate slight warm/yellowish raw sensor tint
                    r_t = min(255, int(round(r * 1.08)))
                    g_t = g
                    b_t = max(0, int(round(b * 0.82)))
                    pixels.append((r_t, g_t, b_t))
            else:
                # Smooth HSV-like RGB gradient bar
                t = x / max(1, width - 1)
                r = int(round(127.5 * (1.0 + math.sin(2.0 * math.pi * (t + 0.0)))))
                g = int(round(127.5 * (1.0 + math.sin(2.0 * math.pi * (t + 1.0 / 3.0)))))
                b = int(round(127.5 * (1.0 + math.sin(2.0 * math.pi * (t + 2.0 / 3.0)))))
                pixels.append((r, g, b))
    return width, height, pixels


def make_side_by_side(
    width: int, height: int, left: List[Pixel], right: List[Pixel], gap: int = 4
) -> Tuple[int, int, List[Pixel]]:
    """Combine Input (left) and RTL Output (right) into one comparison image."""
    out_w = width * 2 + gap
    out: List[Pixel] = []
    for y in range(height):
        row_start = y * width
        out.extend(left[row_start : row_start + width])
        out.extend([(255, 255, 255)] * gap)
        out.extend(right[row_start : row_start + width])
    return out_w, height, out


# -----------------------------------------------------------------------------
# Reference Models & Metrics
# -----------------------------------------------------------------------------
def float_to_q4_12(val: float) -> int:
    q = int(round(val * 4096.0))
    return max(-32768, min(32767, q))


def clamp_u8(val: int) -> int:
    return 0 if val < 0 else (255 if val > 255 else val)


def golden_float_model(
    pixels: List[Pixel], mat: Matrix3x3, off: Offset3
) -> List[Pixel]:
    out: List[Pixel] = []
    for r, g, b in pixels:
        ro = clamp_u8(int(round(mat[0][0] * r + mat[0][1] * g + mat[0][2] * b + off[0])))
        go = clamp_u8(int(round(mat[1][0] * r + mat[1][1] * g + mat[1][2] * b + off[1])))
        bo = clamp_u8(int(round(mat[2][0] * r + mat[2][1] * g + mat[2][2] * b + off[2])))
        out.append((ro, go, bo))
    return out


def fixed_q4_12_model(
    pixels: List[Pixel], qmat: List[List[int]], off: Offset3
) -> List[Pixel]:
    out: List[Pixel] = []
    for r, g, b in pixels:
        sr = (qmat[0][0] * r + qmat[0][1] * g + qmat[0][2] * b + (off[0] << 12) + 2048) >> 12
        sg = (qmat[1][0] * r + qmat[1][1] * g + qmat[1][2] * b + (off[1] << 12) + 2048) >> 12
        sb = (qmat[2][0] * r + qmat[2][1] * g + qmat[2][2] * b + (off[2] << 12) + 2048) >> 12
        out.append((clamp_u8(sr), clamp_u8(sg), clamp_u8(sb)))
    return out


def compute_metrics(ref: List[Pixel], hw: List[Pixel]) -> Tuple[float, float, int, float]:
    n_samples = len(ref) * 3
    sum_abs = 0
    sum_sq = 0
    max_err = 0
    for (r1, g1, b1), (r2, g2, b2) in zip(ref, hw):
        for a, b in ((r1, r2), (g1, g2), (b1, b2)):
            err = abs(a - b)
            sum_abs += err
            sum_sq += err * err
            if err > max_err:
                max_err = err
    mae = sum_abs / n_samples
    mse = sum_sq / n_samples
    rmse = math.sqrt(mse)
    psnr = float("inf") if mse == 0.0 else 10.0 * math.log10((255.0 * 255.0) / mse)
    return mae, rmse, max_err, psnr


# -----------------------------------------------------------------------------
# Verilog Simulation Runner
# -----------------------------------------------------------------------------
def compile_sim(project_dir: Path) -> Path:
    vvp_path = project_dir / "sim" / "image_sim.vvp"
    cmd = [
        "iverilog",
        "-o",
        str(vvp_path),
        str(project_dir / "src" / "color_correction_core.v"),
        str(project_dir / "tb" / "tb_image_sim.v"),
    ]
    res = subprocess.run(cmd, cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"iverilog failed:\n{res.stderr}")
    return vvp_path


def run_preset(
    project_dir: Path,
    vvp_path: Path,
    preset_name: str,
    width: int,
    height: int,
    input_pixels: List[Pixel],
    results_dir: Path,
) -> Dict[str, object]:
    desc, mat, off = PRESETS[preset_name]
    qmat = [[float_to_q4_12(v) for v in row] for row in mat]

    # Write config for Verilog testbench
    cfg_lines = [
        f"{width} {height} 0",
        f"{qmat[0][0]} {qmat[0][1]} {qmat[0][2]}",
        f"{qmat[1][0]} {qmat[1][1]} {qmat[1][2]}",
        f"{qmat[2][0]} {qmat[2][1]} {qmat[2][2]}",
        f"{off[0]} {off[1]} {off[2]}",
    ]
    (project_dir / "sim" / "img_cfg.txt").write_text("\n".join(cfg_lines) + "\n", encoding="ascii")

    # Run vvp simulation
    res = subprocess.run(["vvp", str(vvp_path)], cwd=project_dir, capture_output=True, text=True)
    if res.returncode != 0 or "SIM_OK" not in res.stdout:
        raise RuntimeError(f"vvp failed for {preset_name}:\n{res.stdout}\n{res.stderr}")

    # Read RTL output pixels
    out_hex_lines = (project_dir / "sim" / "output_pixels.hex").read_text(encoding="ascii").splitlines()
    rtl_pixels: List[Pixel] = []
    for line in out_hex_lines:
        val = int(line.strip(), 16)
        rtl_pixels.append(((val >> 16) & 0xFF, (val >> 8) & 0xFF, val & 0xFF))

    if len(rtl_pixels) != len(input_pixels):
        raise RuntimeError(f"Pixel count mismatch: expected {len(input_pixels)}, got {len(rtl_pixels)}")

    # Compare against Fixed-Point model (must be bit-exact) & Float64 Golden Reference
    fixed_ref = fixed_q4_12_model(input_pixels, qmat, off)
    bit_mismatches = sum(1 for a, b in zip(fixed_ref, rtl_pixels) if a != b)

    float_ref = golden_float_model(input_pixels, mat, off)
    mae, rmse, max_err, psnr = compute_metrics(float_ref, rtl_pixels)

    # Save output PNG and side-by-side comparison PNG
    out_png = results_dir / f"{preset_name}_rtl.png"
    cmp_png = results_dir / f"{preset_name}_compare.png"
    write_png(out_png, width, height, rtl_pixels)
    cw, ch, cmp_pixels = make_side_by_side(width, height, input_pixels, rtl_pixels)
    write_png(cmp_png, cw, ch, cmp_pixels)

    return {
        "preset": preset_name,
        "desc": desc,
        "bit_mismatches": bit_mismatches,
        "mae": mae,
        "rmse": rmse,
        "max_err": max_err,
        "psnr": psnr,
        "out_png": out_png,
        "cmp_png": cmp_png,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Real-image Verilog RTL experiment for Color Correction IP Core.")
    parser.add_argument("--input", type=str, default=None, help="Path to input image (.bmp, .ppm, or .png/.jpg with Pillow).")
    parser.add_argument(
        "--preset",
        type=str,
        default="all",
        choices=list(PRESETS.keys()) + ["all"],
        help="Color correction preset to run (default: all).",
    )
    parser.add_argument("--width", type=int, default=160, help="Generated test image width (default: 160).")
    parser.add_argument("--height", type=int, default=120, help="Generated test image height (default: 120).")
    args = parser.parse_args()

    project_dir = Path(__file__).resolve().parent.parent
    sim_dir = project_dir / "sim"
    results_dir = sim_dir / "results"
    results_dir.mkdir(parents=True, exist_ok=True)

    # 1. Load or generate input image
    if args.input:
        in_path = Path(args.input)
        width, height, input_pixels = load_image(in_path)
        print(f"Loaded input image: {in_path} ({width}x{height} = {width*height} pixels)")
    else:
        width, height, input_pixels = generate_colorchecker_image(args.width, args.height)
        print(f"Generated ColorChecker test image ({width}x{height} = {width*height} pixels)")

    input_png = results_dir / "input.png"
    write_png(input_png, width, height, input_pixels)

    # 2. Export input_pixels.hex once
    hex_path = sim_dir / "input_pixels.hex"
    with hex_path.open("w", encoding="ascii") as f:
        for r, g, b in input_pixels:
            f.write(f"{r:02x}{g:02x}{b:02x}\n")

    # 3. Compile Verilog RTL + image testbench once
    vvp_path = compile_sim(project_dir)

    # 4. Run requested preset(s)
    preset_list = list(PRESETS.keys()) if args.preset == "all" else [args.preset]
    print("\n" + "=" * 92)
    print(f"{'Preset':<17} | {'Bit-Exact':<10} | {'MAE':<7} | {'MaxErr':<6} | {'PSNR (dB)':<10} | Output")
    print("-" * 92)

    all_exact = True
    for name in preset_list:
        r = run_preset(project_dir, vvp_path, name, width, height, input_pixels, results_dir)
        exact_str = "PASS (0)" if r["bit_mismatches"] == 0 else f"FAIL ({r['bit_mismatches']})"
        if r["bit_mismatches"] != 0:
            all_exact = False
        psnr_str = "INF" if math.isinf(r["psnr"]) else f"{r['psnr']:.2f} dB"
        print(
            f"{name:<17} | {exact_str:<10} | {r['mae']:<7.4f} | {r['max_err']:<6d} | {psnr_str:<10} | {r['cmp_png'].name}"
        )

    print("=" * 92)
    print(f"Input image saved to: {input_png}")
    print(f"All comparison PNGs saved in: {results_dir}")
    return 0 if all_exact else 1


if __name__ == "__main__":
    sys.exit(main())
