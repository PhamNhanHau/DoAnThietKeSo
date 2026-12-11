# DoAnMonHoc — Color Correction IP Core (FPGA Cyclone V)

Đồ án môn học thiết kế lõi IP phần cứng **Color Correction Matrix (CCM) 3×3** bằng Verilog cho xử lý ảnh/video thời gian thực trên FPGA (**Camera → FPGA → HDMI**), tích hợp giao tiếp **Avalon-MM Slave + Shadow Registers đồng bộ `vsync`** nhắm mục tiêu board **Terasic DE10-Standard (Cyclone V `5CSXFC6D6F31C6`)**.

- **Báo cáo đồ án:** [BaoCao_DoAn_ColorCorrectionIP.pdf](documents/BaoCao_DoAn_ColorCorrectionIP.pdf) | [BaoCao_DoAn_ColorCorrectionIP.docx](documents/BaoCao_DoAn_ColorCorrectionIP.docx)
- **Tài liệu kỹ thuật:** [Kiến trúc phần cứng](docs/architecture.md) | [Báo cáo tổng hợp FPGA & GLS](docs/fpga_synthesis_report.md) | [Tiến độ dự án](docs/PROGRESS.md)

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
├── documents/                         # Báo cáo đồ án hoàn chỉnh (.docx & .pdf)
│   ├── BaoCao_DoAn_ColorCorrectionIP.docx
│   └── BaoCao_DoAn_ColorCorrectionIP.pdf
├── docs/                              # Tài liệu kỹ thuật, số liệu & ảnh minh chứng kết quả
│   ├── PROGRESS.md                    # Tiến độ + Dàn ý báo cáo & Slide thuyết trình
│   ├── architecture.md                # Kiến trúc hệ thống, công thức Q4.12, sơ đồ pipeline 3 tầng
│   ├── fpga_synthesis_report.md       # Báo cáo tài nguyên, Fmax, Avalon-MM register map & GLS
│   └── images/                        # Ảnh kết quả mô phỏng, dạng sóng, tổng hợp & so sánh ảnh thật
└── sim/                               # Thư mục tạm chứa file mô phỏng (.vvp, .vcd — gitignored)
```

---

## Tóm tắt kết quả đã kiểm chứng

| Hạng mục kiểm chứng | Kết quả đạt được |
| :--- | :--- |
| **Mô phỏng chức năng RTL (Icarus Verilog)** | **100% PASS** lõi thuần (6 kịch bản) và Avalon-MM + Shadow Registers (chống xé hình theo `vsync`). |
| **Thực nghiệm ảnh thật (19,200 px × 5 preset)** | **0 lỗi bit-exact**, **PSNR = 63.14 – 71.14 dB**, Max Error $\le 1$ mức xám. |
| **Tổng hợp Cyclone V — Lõi thuần (`core`)** | `120 ALMs (< 1%)`, `320 FF`, `6 DSP (5%)`, `0 BRAM`, **$f_{\max} = 267.88\text{ MHz}$**. |
| **Tổng hợp Cyclone V — Avalon-MM (`avalon`)** | `222 ALMs (< 1%)`, `525 FF`, `6 DSP (5%)`, `0 BRAM`, giảm **45.5% I/O** (`231 → 126` chân), **$f_{\max} = 165.62\text{ MHz}$**. |
| **Đáp ứng chuẩn Video 1080p@60fps (148.5 MHz)** | **Đạt** cả hai phiên bản (dư biên độ timing). |
| **Mô phỏng hậu tổng hợp (ModelSim 10.5b `.vo`)** | **100% PASS (0 Errors)** cho cả `color_correction_core.vo` và `color_correction_avalon.vo`. |

---

## Kết quả mô phỏng & tổng hợp thực tế

### 1. Kiểm chứng chức năng RTL (Icarus Verilog & GTKWave)

#### Lõi thuần `color_correction_core`
![Kết quả console lõi thuần](docs/images/core.png)
![Dạng sóng GTKWave lõi thuần](docs/images/coreWave.png)

#### Phiên bản `color_correction_avalon` (Avalon-MM + Shadow Registers chống xé hình)
![Kết quả console Avalon-MM](docs/images/avalon.png)
![Dạng sóng GTKWave Avalon-MM](docs/images/avalonWave.png)
![Giản đồ chống xé hình và giao dịch Avalon-MM](docs/images/antitearing_avalon_timing.png)

### 2. Thực nghiệm trên ảnh thật (Python + Verilog RTL)

![Kết quả thực nghiệm Python và PSNR](docs/images/pythonTest.png)

| Preset hiệu chỉnh | So sánh Ảnh gốc (trái) — Ảnh qua RTL Verilog (phải) |
| :--- | :---: |
| **White Balance (Cân bằng trắng)** | ![White Balance](docs/images/white_balance_compare.png) |
| **Vivid (Tăng bão hòa màu)** | ![Vivid](docs/images/vivid_compare.png) |
| **Sepia (Tông màu cổ điển)** | ![Sepia](docs/images/sepia_compare.png) |
| **Grayscale (Ảnh xám)** | ![Grayscale](docs/images/grayscale_compare.png) |
| **Brightness & Contrast** | ![Brightness Contrast](docs/images/bright_contrast_compare.png) |

### 3. Tổng hợp FPGA Intel Cyclone V (Quartus Prime 18.1)

| Phiên bản | Báo cáo tài nguyên (Resource Utilization) | Tần số cực đại ($f_{\max}$) |
| :--- | :---: | :---: |
| **Lõi thuần (`core`)** | ![Resource Core](docs/images/synthesisCoreRp.png) | ![Fmax Core](docs/images/synthesiCoreFmax.png) |
| **Avalon-MM (`avalon`)** | ![Resource Avalon](docs/images/synthesisAvalonRp.png) | ![Fmax Avalon](docs/images/systhesisAvalonFmax.png) |

### 4. Mô phỏng hậu tổng hợp Gate-Level Simulation (ModelSim 10.5b `.vo`)

#### Gate-Level Waveform — `color_correction_core.vo`
![ModelSim GLS Core](docs/images/synthesisCoreWave.png)

#### Gate-Level Waveform — `color_correction_avalon.vo`
![ModelSim GLS Avalon](docs/images/synthesisAvalonWave.png)

---

## Hướng dẫn chạy nhanh

### 1. Chạy Unit Test (Icarus Verilog + GTKWave)
```powershell
# Lõi thuần:
iverilog -o sim\color_correction_core.vvp src\color_correction_core.v tb\color_correction_core_tb.v
vvp sim\color_correction_core.vvp
gtkwave sim\color_correction_core.vcd

# Phiên bản Avalon-MM + Shadow Registers:
iverilog -o sim\color_correction_avalon.vvp src\color_correction_core.v src\color_correction_avalon.v tb\color_correction_avalon_tb.v
vvp sim\color_correction_avalon.vvp
gtkwave sim\color_correction_avalon.vcd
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
