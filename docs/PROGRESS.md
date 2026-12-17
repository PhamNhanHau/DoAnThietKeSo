# Tiến Độ Đồ Án & Hướng Dẫn Viết Báo Cáo / Làm Slide

> **Đề tài:** Thiết kế lõi IP phần cứng hiệu chỉnh màu sắc thời gian thực (**Color Correction Matrix IP Core**) cho FPGA (Camera → FPGA → HDMI).
> **Cập nhật lần cuối:** 2026-12-16

---

## 1. Trạng thái tiến độ hiện tại (Checklist)

| Hạng mục | Trạng thái | File liên quan | Kết quả kiểm chứng |
|---|:---:|---|---|
| **1. Thiết kế RTL lõi CCM 3×3 (Pipeline 3 tầng, Q4.12)** | ✅ Hoàn thành | `src/color_correction_core.v` | Throughput 1 pixel/clock, Latency 3 cycles, có `bypass` + đồng bộ `valid/hsync/vsync` |
| **2. Bọc Bus Avalon-MM + Shadow Registers theo `vsync`** | ✅ Hoàn thành | `src/color_correction_avalon.v` | 14 thanh ghi 32-bit, chống xé hình (*anti-tearing*), giảm **45.5% số chân I/O** |
| **3. Unit Test tự kiểm tra (Icarus Verilog)** | ✅ Hoàn thành | `tb/color_correction_core_tb.v`, `tb/color_correction_avalon_tb.v` | **100% PASS (0 lỗi)** cả 2 testbench |
| **4. Thực nghiệm trên ảnh thật + Đánh giá PSNR** | ✅ Hoàn thành | `tb/tb_image_sim.v`, `scripts/run_image_experiment.py`, `docs/images/` | **0 lỗi bit-exact** (57,600 mẫu/ảnh), **PSNR = 63.14 – 71.14 dB**, MaxErr $\le 1$ |
| **5. Tổng hợp FPGA Cyclone V (DE10-Standard — Quartus 18.1)** | ✅ Hoàn thành | `quartus/build_quartus.tcl`, `quartus/build_avalon.tcl`, `docs/fpga_synthesis_report.md` | **0 Errors**; `< 1% ALM`, `6 DSP`, `0 BRAM`; **$f_{\max}$ = 267.88 MHz** (lõi thuần) / **165.62 MHz** (Avalon-MM) — vượt chuẩn 1080p@60fps (148.5 MHz) |
| **6. Mô phỏng hậu tổng hợp (Gate-Level Simulation — ModelSim 10.5b)** | ✅ Hoàn thành | `quartus/run_modelsim_gls.do`, `quartus/run_modelsim_avalon_gls.do` | **100% PASS (0 Errors)** trên cả 2 netlist mức cổng `.vo` Cyclone V |
| **7. Báo cáo đồ án Word & Slide thuyết trình** | ✅ Hoàn thành | `BaoCao_DoAn_ColorCorrectionIP.docx`, `Slide_ThuyetTrinh_ColorCorrectionIP.pptx` | Báo cáo 16 trang (đủ sơ đồ, bảng biểu, Mục lục tự động, Tài liệu tham khảo) & 10 Slide có kịch bản thuyết trình (Speaker Notes) |
| **8. Mô phỏng Video thật qua Avalon-MM** | ✅ Hoàn thành | `tb/tb_video_sim.v`, `scripts/run_video_experiment.py`, `sim/results/video_demo_compare.mp4` | **0 lỗi bit-exact** trên **2,448,000 pixel** (240×136 × 75 frame, đổi 5 preset giữa khung hình chống xé hình), **PSNR = 60.45 – 69.18 dB** (*Big Buck Bunny © Blender Foundation, CC BY 3.0*) |
| **9. Mở rộng Linear-Light ISP (Degamma/Gamma LUT)** | ✅ Hoàn thành | `src/lut_srgb_degamma.v`, `src/lut_srgb_gamma.v`, `src/isp_color_pipeline.v`, `tb/isp_color_pipeline_tb.v`, `scripts/run_isp_experiment.py` | **100% PASS** unit test (5 chu kỳ, M10K BRAM); **0 lỗi bit-exact** ảnh thật; PSNR so với chuẩn vật lý tuyến tính tăng từ `22.73–28.64 dB` → **`46.27–51.68 dB`** (MAE `0.39–0.70`) |
| **10. Mở rộng Auto White Balance (Gray World phần cứng)** | ✅ Hoàn thành | `src/awb_gray_world.v`, `src/isp_awb_pipeline.v`, `tb/isp_awb_pipeline_tb.v`, `tb/tb_awb_sim.v`, `scripts/run_awb_experiment.py` | **100% PASS** unit test (bộ chia tuần tự 13 chu kỳ, 0 DSP, kẹp biên `[0.5, 2.0]`); **0 lỗi bit-exact** vòng kín 2 khung hình trên 3 kịch bản ám màu |
| **11. Nâng cấp 12-bit Linear-Light ISP (`Degamma 8→12b`, `Gamma 12→8b`)** | ✅ Hoàn thành | `src/lut_srgb_degamma_12b.v`, `src/lut_srgb_gamma_12b.v`, `src/color_correction_core_12b.v`, `src/isp_awb_pipeline_12b.v`, `scripts/run_isp_12b_experiment.py` | **100% PASS** unit test (bảo toàn chi tiết vùng tối `1..10` sai số 0); **0 lỗi bit-exact**; PSNR tăng từ `46.27–51.68 dB` (8-bit) → **`59.07–68.32 dB`** (12-bit, MAE `0.01–0.08`) |
| **12. Robust AWB (Lọc điểm ảnh + IIR Smoothing) & Demo Video động** | ✅ Hoàn thành | `src/awb_robust_gray_world.v`, `tb/isp_awb_pipeline_12b_tb.v`, `tb/tb_awb_video_sim.v`, `scripts/run_awb_video_experiment.py`, `sim/results/awb_video_demo_compare.mp4` | **0 lỗi bit-exact** trên **1,958,400 pixel** (60 frame, 3 nguồn sáng thay đổi) và toàn bộ gain từng frame; lọc mượt IIR (`alpha = 1/4`) bám mượt chuyển cảnh (*Big Buck Bunny © Blender Foundation, CC BY 3.0*) |
| **13. Tổng hợp Cyclone V cho `isp_awb_pipeline_12b` (Quartus 18.1)** | ✅ Hoàn thành | `quartus/build_isp12b.tcl`, `docs/fpga_synthesis_report.md` | **0 Errors**; `1,002 ALMs (2%)`, `1,826 FF`, `6 DSP (5%)`, `15 M10K BRAM (3%)`, **$f_{\max} = 166.09\text{ MHz}$** (Slow 85°C) / **166.39 MHz** (Slow 0°C) — **MET 1080p@60fps (148.5 MHz)** cả 4 góc |

---

## 2. Nguồn số liệu & hình ảnh có sẵn trong repo (dùng cho Báo cáo & Slide)

Thành viên chỉ cần `git pull` là có sẵn toàn bộ dữ liệu đã xác thực:

1. **Cơ sở lý thuyết & Kiến trúc hệ thống:**
   - File: `docs/architecture.md`
   - Gồm: Sơ đồ hệ thống Camera → FPGA → HDMI (Mermaid), công thức ma trận 3×3 + offset, giải thích số học Q4.12 (`1.0 = 4096`), sơ đồ pipeline 3 tầng.
2. **Bản đồ thanh ghi Avalon-MM, Tài nguyên FPGA, $f_{\max}$ & Gate-Level Sim:**
   - File: `docs/fpga_synthesis_report.md`
   - Gồm: Bảng tài nguyên Cyclone V `5CSXFC6D6F31C6` (DE10-Standard), bảng Setup/Hold Slack 4 góc nhiệt độ, bảng bản đồ 14 thanh ghi Avalon-MM, bảng so sánh lõi thuần vs Avalon-MM, kết quả Gate-Level Simulation trên ModelSim 10.5b.
3. **Kết quả thực nghiệm ảnh trực quan (Trước / Sau chạy qua Verilog RTL):**
   - Thư mục: `docs/images/` (kéo thả trực tiếp vào Word / PowerPoint):
     - `docs/images/white_balance_compare.png` — Khử ám vàng (**PSNR 63.14 dB**, Bit-Exact PASS)
     - `docs/images/vivid_compare.png` — Tăng bão hòa 3×3 (**PSNR 64.31 dB**, Bit-Exact PASS)
     - `docs/images/sepia_compare.png` — Hiệu ứng Sepia 3×3 (**PSNR 67.17 dB**, Bit-Exact PASS)
     - `docs/images/grayscale_compare.png` — Ảnh xám BT.601 (**PSNR 71.14 dB**, Bit-Exact PASS)
     - `docs/images/bright_contrast_compare.png` — Tăng sáng & tương phản (**PSNR 64.40 dB**, Bit-Exact PASS)
4. **Kết quả thực nghiệm mở rộng (tạo tự động trong `sim/results/` khi chạy script):**
   - `scripts/run_video_experiment.py` → `sim/results/video_demo_compare.mp4` & `.gif` (75 frame video thật qua Avalon-MM; ghi nguồn *Big Buck Bunny © Blender Foundation, CC BY 3.0* nếu chèn vào báo cáo/slide).
   - `scripts/run_isp_experiment.py` → `sim/results/isp_<preset>_compare.png` (so sánh 3 khung: *Original | sRGB CCM | Linear-Light ISP*).
   - `scripts/run_isp_12b_experiment.py` → `sim/results/isp12b_<preset>_compare.png` (so sánh 3 khung: *Original | 8-bit Linear ISP | 12-bit Linear ISP*, PSNR **59.07–68.32 dB**).
   - `scripts/run_awb_experiment.py` → `sim/results/awb_<cast>_compare.png` (so sánh 3 khung: *Neutral Ground Truth | Cast Input | Hardware AWB Output*).
   - `scripts/run_awb_video_experiment.py` → `sim/results/awb_video_demo_compare.mp4` & `.gif` (60 frame video thật 3 nguồn sáng thay đổi, 12-bit Robust AWB + IIR `alpha=1/4`; ghi nguồn *Big Buck Bunny © Blender Foundation, CC BY 3.0*).

---

## 3. Gợi ý dàn ý Báo cáo đồ án (5 Chương)

- **Chương 1: Giới thiệu & Đặt vấn đề**
  - Nhu cầu hiệu chỉnh màu thời gian thực cho camera/video Full HD 1080p@60fps (148.5 triệu pixel/giây) và lý do triển khai bằng phần cứng FPGA thay vì CPU.
  - Mục tiêu đề tài: Lõi IP 3×3 CCM, thông lượng 1 pixel/clock, hỗ trợ bus Avalon-MM cho DE10-Standard.
- **Chương 2: Cơ sở lý thuyết & Kiến trúc phần cứng**
  - Phép biến đổi ma trận màu 3×3 + Offset; số dấu phẩy cố định **Q4.12** (`signed [15:0]`), làm tròn `+2048` (*round-to-nearest*) và bão hòa `[0, 255]`.
  - Kiến trúc **Pipeline 3 tầng** (Tầng 1: 9 phép nhân; Tầng 2: cộng + offset + làm tròn; Tầng 3: dịch phải 12 bit + clamp + mux bypass).
  - Giao tiếp **Avalon-MM Slave** và cơ chế **Double-Buffer Shadow Registers** cập nhật tại cạnh lên `vsync` chống xé hình.
- **Chương 3: Thiết kế RTL & Kiểm chứng mô phỏng**
  - Trình bày sơ đồ khối & cổng vào/ra của `color_correction_core.v` và `color_correction_avalon.v`.
  - Kết quả Unit Test (6 kịch bản lõi thuần + kiểm chứng chống xé hình Avalon-MM).
  - Thực nghiệm End-to-End trên ảnh ColorChecker (19,200 pixel × 5 preset): trình bày bảng **MAE / MaxErr / PSNR (63–71 dB)** và chèn các ảnh trong `docs/images/`.
- **Chương 4: Tổng hợp FPGA (Quartus 18.1) & Mô phỏng hậu tổng hợp (ModelSim 10.5b)**
  - Bảng tài nguyên trên **Cyclone V `5CSXFC6D6F31C6`** (`120–222 ALMs < 1%`, `6 DSPs`, `0 BRAM`).
  - Phân tích **TimeQuest STA**: $f_{\max} = 267.88\text{ MHz}$ (lõi thuần) và $165.62\text{ MHz}$ (Avalon-MM) đều vượt chuẩn 1080p@60fps (148.5 MHz), Setup/Hold Slack đều **MET** cả 4 góc.
  - So sánh lợi ích khi bọc Avalon-MM (giảm I/O từ 231 → 126 chân, tức **-45.5%**).
  - Kết quả **Post-Fit Gate-Level Simulation** trên ModelSim 10.5b (**0 Errors**).
- **Chương 5: Kết luận & Hướng phát triển**
  - Tóm tắt các chỉ tiêu đạt được; hướng mở rộng (ghép với Camera OV5640 + HDMI TX trên DE10-Standard, thêm Gamma LUT / Auto White Balance).

---

## 4. Gợi ý khung Slide thuyết trình (10 Slide)

1. **Slide 1 — Trang bìa:** Tên đề tài, tên nhóm, GVHD.
2. **Slide 2 — Bài toán thực tế:** Ảnh camera bị lệch màu & yêu cầu 148.5 Mpixel/s (1080p@60fps).
3. **Slide 3 — Kiến trúc hệ thống:** Sơ đồ Camera → FPGA (CCM IP) → HDMI (`docs/architecture.md`).
4. **Slide 4 — Thuật toán & Số học Q4.12:** Ma trận 3×3 + Offset, quy đổi Q4.12, làm tròn +2048 & clamp `[0, 255]`.
5. **Slide 5 — Thiết kế Pipeline 3 tầng:** Sơ đồ 3 tầng (Latency = 3 cycles, Throughput = 1 pixel/clock, đồng bộ `hsync/vsync`).
6. **Slide 6 — Chuẩn hóa IP (Avalon-MM + Shadow Registers):** Bản đồ 14 thanh ghi & cơ chế cập nhật ở `vsync` chống xé hình.
7. **Slide 7 — Kiểm chứng chức năng & Ảnh thật:** Bảng PSNR (63–71 dB, 0 lỗi bit-exact) + chèn `white_balance_compare.png`, `vivid_compare.png`, `sepia_compare.png`.
8. **Slide 8 — Kết quả tổng hợp Quartus 18.1 (Cyclone V):** Bảng so sánh ALM / FF / 6 DSP / I/O (-45.5%) và $f_{\max}$ (267.88 MHz / 165.62 MHz).
9. **Slide 9 — Mô phỏng hậu tổng hợp (ModelSim 10.5b):** Kết quả Gate-Level Simulation `.vo` (**0 Errors**).
10. **Slide 10 — Kết luận & Q&A.**

---

## 5. Hình ảnh gợi ý chụp thêm (nếu có máy cài Quartus / GTKWave)
- **RTL Viewer:** Mở `quartus/color_correction_core.qpf` hoặc `color_correction_avalon.qpf` → `Tools → Netlist Viewers → RTL Viewer` → chụp sơ đồ khối phần cứng.
- **Chip Planner:** `Tools → Chip Planner` → chụp vị trí 6 khối DSP & logic trên chip Cyclone V.
- **Dạng sóng mô phỏng:** Chạy Unit Test rồi mở `gtkwave sim/color_correction_avalon.vcd` → chụp đoạn `vsync_in` chuyển từ ma trận cũ sang ma trận mới (minh họa chống xé hình cực đẹp!).
