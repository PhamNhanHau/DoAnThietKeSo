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
│   ├── color_correction_avalon.v      # Lớp bọc Avalon-MM Slave + Shadow Registers đồng bộ vsync
│   ├── lut_srgb_degamma.v             # Bảng tra sRGB -> Linear (256x8 ROM, M10K BRAM, 1 chu kỳ)
│   ├── lut_srgb_gamma.v               # Bảng tra Linear -> sRGB (256x8 ROM, M10K BRAM, 1 chu kỳ)
│   ├── isp_color_pipeline.v           # Pipeline Linear-Light ISP (Degamma -> CCM -> Gamma, 5 chu kỳ)
│   ├── awb_gray_world.v               # Bộ thống kê & chia tuần tự 13 chu kỳ (0 DSP) Auto White Balance
│   └── isp_awb_pipeline.v             # Mini-ISP hoàn chỉnh (Degamma -> AWB + CCM -> Gamma, 5 chu kỳ)
├── tb/                                # Testbench kiểm chứng
│   ├── color_correction_core_tb.v     # Unit test 6 kịch bản cho lõi thuần
│   ├── color_correction_avalon_tb.v   # Unit test Avalon-MM & chống xé hình trước/sau vsync
│   ├── isp_color_pipeline_tb.v        # Unit test Linear-Light ISP (6 kịch bản)
│   ├── isp_awb_pipeline_tb.v          # Unit test Mini-ISP + AWB Gray World (5 kịch bản)
│   ├── tb_image_sim.v                 # Testbench bơm ảnh thật (.hex) qua lõi thuần
│   ├── tb_video_sim.v                 # Testbench bơm video thật (.bin) qua Avalon-MM (đổi preset giữa frame)
│   ├── tb_isp_image_sim.v             # Testbench bơm ảnh thật qua isp_color_pipeline
│   └── tb_awb_sim.v                   # Testbench vòng kín 2 khung hình cho isp_awb_pipeline
├── scripts/
│   ├── run_image_experiment.py        # Thực nghiệm ảnh thật (Python stdlib + Icarus Verilog + PSNR)
│   ├── run_video_experiment.py        # Thực nghiệm video thật (OpenCV + Avalon-MM + MP4/GIF)
│   ├── run_isp_experiment.py          # So sánh sRGB CCM vs Linear-Light ISP (Python stdlib)
│   └── run_awb_experiment.py          # Thực nghiệm vòng kín Hardware AWB Gray World (Python stdlib)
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
| **Thực nghiệm Video thật qua Avalon-MM (75 frame, 2.45M px)** | **0 lỗi bit-exact**, **PSNR = 60.45 – 69.18 dB**, kiểm chứng đổi preset giữa khung hình chống xé hình ở `vsync` (*Big Buck Bunny © Blender Foundation, CC BY 3.0*). |
| **Mở rộng Linear-Light ISP (`Degamma → CCM → Gamma LUT`)** | **100% PASS** unit test (5 chu kỳ, M10K BRAM); **0 lỗi bit-exact** ảnh thật; PSNR so với chuẩn vật lý tuyến tính tăng từ `22.73–28.64 dB` → **`46.27–51.68 dB`** (MAE `0.39–0.70`). |
| **Mở rộng Auto White Balance (`awb_gray_world` + `isp_awb_pipeline`)** | **100% PASS** unit test (bộ chia tuần tự 13 chu kỳ, 0 DSP, kẹp biên `[0.5, 2.0]`); **0 lỗi bit-exact** vòng kín 2 khung hình trên 3 kịch bản ám màu. |
| **Nâng cấp 12-bit Linear-Light ISP (`isp_awb_pipeline_12b`)** | **100% PASS** unit test (bảo toàn chi tiết vùng tối sRGB `1..10` sai số 0); **0 lỗi bit-exact** ảnh thật; PSNR so với chuẩn tuyến tính tăng từ `46.27–51.68 dB` (8-bit) → **`59.07–68.32 dB`** (12-bit, MAE `0.01–0.08`). |
| **Tổng hợp Cyclone V — 12-bit Mini-ISP + Robust AWB (`isp_awb_pipeline_12b`)** | `1,002 ALMs (2%)`, `1,826 FF`, `6 DSP (5%)`, `15 M10K BRAM (3% / 107,520 bits)`, `127 I/O (25%)`, **$f_{\max} = 166.09\text{ MHz}$** (Slow 85°C) / **166.39 MHz** (Slow 0°C) — **MET 1080p@60fps (148.5 MHz)** cả 4 góc. |
| **Robust AWB + IIR Video Demo (`awb_robust_gray_world`)** | **0 lỗi bit-exact** trên **1,958,400 pixel** (60 frame × 240×136) và toàn bộ hệ số gain từng frame; lọc bỏ điểm ảnh cháy sáng/tối/bão hòa + lọc mượt IIR (`alpha = 1/4`) bám mượt 3 nguồn sáng thay đổi (*Big Buck Bunny © Blender Foundation, CC BY 3.0*). |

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

## Yêu cầu phần mềm & Cài đặt môi trường

Toàn bộ luồng thiết kế, mô phỏng và tổng hợp có thể chạy lại trên Windows với bộ công cụ miễn phí sau:

| Phần mềm | Phiên bản sử dụng | Vai trò trong dự án | Ghi chú cài đặt |
| :--- | :--- | :--- | :--- |
| **Icarus Verilog** | `11.0` / `12.0` (`iverilog`, `vvp`) | Biên dịch & chạy Unit Test RTL, mô phỏng ảnh thật | Tải bản cài Windows tại [bleyer.org/icarus](https://bleyer.org/icarus/), tích chọn **Add executable folder(s) to PATH** (đi kèm sẵn GTKWave). |
| **GTKWave** | `3.3.x` (`gtkwave`) | Xem dạng sóng `.vcd` kiểm chứng timing & tín hiệu | Cài kèm cùng bộ cài Icarus Verilog ở trên. |
| **Python 3** | `3.10+` *(chỉ dùng thư viện chuẩn)* | Chạy thực nghiệm ảnh ColorChecker & tính MAE / PSNR | Tải tại [python.org](https://www.python.org/downloads/), **không cần cài thêm pip package**. |
| **Intel Quartus Prime Lite** | `18.1.0 Build 625` + gói **Cyclone V** | Tổng hợp, Place & Route, phân tích TimeQuest STA | Chọn thành phần **Quartus Prime Lite** + **Cyclone V device support** khi cài (ví dụ `D:\Tool\Quartus\18.1`). |
| **ModelSim-Altera Starter** | `10.5b` (`vsim`) | Chạy Post-Fit Gate-Level Simulation (`.vo`) | Cài kèm trong bộ cài Intel Quartus Prime Lite 18.1. |

Kiểm tra nhanh sau khi cài đặt:
```powershell
iverilog -V | Select-Object -First 1
gtkwave --version
python --version
```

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

# Phiên bản Linear-Light ISP (Degamma + CCM + Gamma LUT):
iverilog -g2005 -o sim\isp_tb.vvp src\lut_srgb_degamma.v src\lut_srgb_gamma.v src\color_correction_core.v src\isp_color_pipeline.v tb\isp_color_pipeline_tb.v
vvp sim\isp_tb.vvp

# Phiên bản Mini-ISP + Auto White Balance (Gray World):
iverilog -g2005 -o sim\awb_tb.vvp src\lut_srgb_degamma.v src\lut_srgb_gamma.v src\color_correction_core.v src\awb_gray_world.v src\isp_awb_pipeline.v tb\isp_awb_pipeline_tb.v
vvp sim\awb_tb.vvp

# Phiên bản 12-bit Linear-Light Mini-ISP + Robust AWB + Temporal IIR:
iverilog -g2005 -o sim\isp12b_tb.vvp src\lut_srgb_degamma_12b.v src\lut_srgb_gamma_12b.v src\color_correction_core_12b.v src\awb_robust_gray_world.v src\isp_awb_pipeline_12b.v tb\isp_awb_pipeline_12b_tb.v
vvp sim\isp12b_tb.vvp
```

### 2. Chạy thực nghiệm trên ảnh & video thật (không cần board FPGA)
```powershell
# Ảnh thật (lõi thuần):
python scripts\run_image_experiment.py --preset all
# Hoặc trên ảnh riêng (.bmp / .ppm):
python scripts\run_image_experiment.py --input path\to\image.bmp --preset white_balance

# So sánh sRGB CCM vs Linear-Light ISP (Degamma/Gamma LUT):
python scripts\run_isp_experiment.py --preset all

# So sánh độ chính xác 8-bit vs 12-bit Linear-Light ISP:
python scripts\run_isp_12b_experiment.py --preset all

# Vòng kín Auto White Balance (Gray World 2 khung hình):
python scripts\run_awb_experiment.py

# Video thật qua Avalon-MM (cần môi trường Python có OpenCV + NumPy + Pillow):
python scripts\run_video_experiment.py --input sim\sample_video.mp4

# Video thật với ánh sáng thay đổi + 12-bit Robust AWB + IIR Smoothing:
python scripts\run_awb_video_experiment.py --input sim\sample_video.mp4
```

### 3. Tổng hợp FPGA & Gate-Level Simulation (Quartus 18.1 + ModelSim 10.5b)
```powershell
cd quartus
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_quartus.tcl
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_avalon.tcl
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_isp12b.tcl

cd ..
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_gls.do
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_avalon_gls.do
```
