# DoAnMonHoc — Color Correction IP Core (FPGA Cyclone V)

Đồ án môn học thiết kế lõi IP phần cứng **Color Correction Matrix (CCM) 3×3** bằng Verilog cho xử lý ảnh/video thời gian thực trên FPGA (**Camera → FPGA → HDMI**), tích hợp giao tiếp **Avalon-MM Slave + Shadow Registers đồng bộ `vsync`** nhắm mục tiêu board **Terasic DE10-Standard (Cyclone V `5CSXFC6D6F31C6`)**.

> **Dành cho thành viên viết báo cáo & làm slide:** Đọc trước [docs/PROGRESS.md](docs/PROGRESS.md) — đã tổng hợp đầy đủ tiến độ, dàn ý báo cáo, khung 10 slide thuyết trình, số liệu và ảnh so sánh Trước/Sau.

---

## Cấu trúc thư mục

```text
DoAnMonHoc/
├── src/                               # Mã nguồn Verilog RTL
│   ├── color_correction_core.v        # Lõi CCM 3x3 pipeline 3 tầng (Q4.12, offset, round, clamp, bypass)
│   └── color_correction_avalon.v      # Lớp bọc Avalon-MM Slave + Shadow Registers đồng bộ vsync
├── tb/                                # Testbench kiểm chứng
│   ├── color_correction_core_tb.v     # Unit test 6 kịch bản cho lõi thuần
│   ├── color_correction_avalon_tb.v   # Unit test Avalon-MM & chống xé hình trước/sau vsync
│   └── tb_image_sim.v                 # Testbench bơm ảnh thật (.hex) ở tốc độ 1 pixel/clock
├── scripts/
│   └── run_image_experiment.py        # Thực nghiệm ảnh thật (Python stdlib + Icarus Verilog + PSNR)
├── quartus/                           # Tổng hợp FPGA (Quartus Prime 18.1) & Gate-Level Sim (ModelSim)
│   ├── color_correction_core.qpf/.qsf/.sdc
│   ├── color_correction_avalon.qpf/.qsf
│   ├── build_quartus.tcl              # Script tổng hợp lõi thuần trên Cyclone V
│   ├── build_avalon.tcl               # Script tổng hợp phiên bản Avalon-MM trên Cyclone V
│   ├── run_modelsim_gls.do            # Post-fit Gate-Level Simulation (lõi thuần)
│   └── run_modelsim_avalon_gls.do     # Post-fit Gate-Level Simulation (Avalon-MM)
├── docs/                              # Tài liệu báo cáo, số liệu & hình ảnh kết quả
│   ├── PROGRESS.md                    # Tiến độ + Dàn ý báo cáo & Slide thuyết trình
│   ├── architecture.md                # Kiến trúc hệ thống, công thức Q4.12, sơ đồ pipeline 3 tầng
│   ├── fpga_synthesis_report.md       # Báo cáo tài nguyên, Fmax, Avalon-MM register map & GLS
│   └── images/                        # Ảnh PNG so sánh Trước/Sau chạy qua Verilog RTL
└── sim/                               # Thư mục tạm chứa file mô phỏng (.vvp, .vcd — gitignored)
```

---

## Tóm tắt kết quả đã kiểm chứng

- **Mô phỏng chức năng (Icarus Verilog):** `100% PASS` cả lõi thuần (6 kịch bản) và phiên bản Avalon-MM (chống xé hình theo `vsync`).
- **Thực nghiệm ảnh thật (19,200 pixel × 5 preset):** **0 lỗi bit-exact**, **PSNR = 63.14 – 71.14 dB**, Max Error $\le 1$ mức xám.
- **Tổng hợp FPGA (Quartus 18.1 — Cyclone V `5CSXFC6D6F31C6`):**
  - Lõi thuần: `120 ALMs (< 1%)`, `320 FF`, `6 DSP (5%)`, `0 BRAM`, **$f_{\max} = 267.88\text{ MHz}$**.
  - Avalon-MM + Shadow: `222 ALMs (< 1%)`, `525 FF`, `6 DSP (5%)`, `0 BRAM`, giảm **45.5% I/O** (`231 → 126` chân), **$f_{\max} = 165.62\text{ MHz}$** (đều vượt chuẩn **1080p@60fps = 148.5 MHz**).
- **Mô phỏng hậu tổng hợp (ModelSim 10.5b Gate-Level `.vo`):** **100% PASS (0 Errors)** cho cả 2 phiên bản.

---

## Hướng dẫn chạy nhanh

### 1. Chạy Unit Test (Icarus Verilog + GTKWave)
```powershell
# Lõi thuần:
iverilog -o sim\color_correction_core.vvp src\color_correction_core.v tb\color_correction_core_tb.v
vvp sim\color_correction_core.vvp

# Phiên bản Avalon-MM + Shadow Registers:
iverilog -o sim\color_correction_avalon.vvp src\color_correction_core.v src\color_correction_avalon.v tb\color_correction_avalon_tb.v
vvp sim\color_correction_avalon.vvp
```

### 2. Chạy thực nghiệm trên ảnh thật (không cần board FPGA)
```powershell
python scripts\run_image_experiment.py --preset all
# Hoặc trên ảnh riêng (.bmp / .ppm):
python scripts\run_image_experiment.py --input path\to\image.bmp --preset white_balance
```

### 3. Tổng hợp FPGA & Gate-Level Simulation (Quartus 18.1 + ModelSim 10.5b)
```powershell
cd quartus
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_quartus.tcl
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_avalon.tcl

cd ..
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_gls.do
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_avalon_gls.do
```
