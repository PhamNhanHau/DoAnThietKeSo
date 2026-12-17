# Báo Cáo Tổng Hợp & Phân Tích Thời Gian FPGA (Quartus Prime 18.1)

## 1. Thông tin môi trường tổng hợp
- **Công cụ:** Intel Quartus Prime Lite Edition 18.1.0 Build 625
- **Board / FPGA mục tiêu:** Terasic DE10-Standard — **Cyclone V `5CSXFC6D6F31C6`**
- **Top-level module:** `color_correction_core` (`src/color_correction_core.v`)
- **Ràng buộc thời gian (`quartus/color_correction_core.sdc`):**
  - Clock mục tiêu: **148.5 MHz** ($T = 6.734\text{ ns}$ — chuẩn video **Full HD 1080p@60fps**)
  - Chế độ tối ưu: `HIGH PERFORMANCE EFFORT`
- **Trạng thái biên dịch:** **Thành công — 0 Errors** (Analysis & Synthesis, Fitter, Assembler, TimeQuest Timing Analyzer).

---

## 2. Báo cáo tài nguyên phần cứng (Fitter Summary)

| Tài nguyên FPGA | Đã sử dụng | Tổng trên `5CSXFC6D6F31C6` | Tỷ lệ |
|---|---:|---:|---:|
| **Logic utilization (ALMs)** | **120** | 41,910 | **< 1%** |
| **Total Registers (Flip-Flops)** | **320** | — | — |
| **DSP Blocks** | **6** | 112 | **5%** |
| **Block Memory (RAM Blocks)** | **0** | 553 | **0%** |
| **I/O Pins** | **231** | 499 | **46%** |

> **Nhận xét tài nguyên:**
> - 9 phép nhân cố định Q4.12 (`16-bit × 9-bit`) được Quartus tự động đóng gói tối ưu vào chỉ **6 khối Variable Precision DSP** của Cyclone V (mỗi khối DSP xử lý được tối đa 2 phép nhân 18×18).
> - Không tiêu tốn bất kỳ khối RAM nội bộ nào (**0 BRAM**) nhờ kiến trúc streaming 1 pixel/clock.
> - Chiếm **< 1% ALM**, rất gọn nhẹ để tích hợp chung với khối Camera Capture, HDMI TX và bộ xử lý HPS/Nios II trên cùng chip DE10-Standard.

---

## 3. Báo cáo phân tích thời gian tĩnh (TimeQuest STA)

### 3.1. Tần số hoạt động tối đa ($f_{\max}$)

| Góc nhiệt độ / điện áp (Timing Corner) | $f_{\max}$ | Restricted $f_{\max}$ | Đánh giá so với 1080p@60fps (148.5 MHz) |
|---|---:|---:|---|
| **Slow 1100mV 85°C Model** | **279.56 MHz** | 279.56 MHz | Vượt chuẩn **1.88×** |
| **Slow 1100mV 0°C Model (Worst-case)** | **267.88 MHz** | 267.88 MHz | Vượt chuẩn **1.80×** |

### 3.2. Kiểm tra Setup / Hold Slack tại 148.5 MHz ($T = 6.734\text{ ns}$)

| Timing Corner | Setup Slack (ns) | Hold Slack (ns) | Min Pulse Width Slack (ns) | TNS | Trạng thái |
|---|---:|---:|---:|---:|:---:|
| Slow 1100mV 85°C | +3.157 | +0.292 | +2.750 | 0.000 | **MET** |
| Slow 1100mV 0°C | **+3.001** | +0.247 | +2.676 | 0.000 | **MET** |
| Fast 1100mV 85°C | +4.757 | +0.186 | +2.785 | 0.000 | **MET** |
| Fast 1100mV 0°C | +4.842 | **+0.150** | +2.784 | 0.000 | **MET** |

> **Kết luận Timing:** Toàn bộ 4 góc nhiệt độ/điện áp đều **đạt chuẩn 100% (0 vi phạm Setup/Hold)**. Với $f_{\max} = 267.88\text{ MHz}$ ở góc xấu nhất, lõi IP đáp ứng dư dả **Full HD 1080p@60fps (148.5 MHz)** và đủ khả năng xử lý lên tới **QHD 1440p@60fps (~241.5 MHz)** thời gian thực.

---

## 4. So sánh phiên bản có Bus **Avalon-MM + Shadow Registers** (`color_correction_avalon`)

Để sẵn sàng tích hợp vào **Intel Platform Designer (Qsys)** trên DE10-Standard và chống xé màu giữa khung hình (*anti-tearing*), lõi IP được bọc thêm giao tiếp **Avalon-MM Slave** (`src/color_correction_avalon.v`) với cơ chế **Double-Buffering (Shadow → Active Registers)** chỉ cập nhật đồng loạt tại cạnh lên `vsync_in`.

### 4.1. Bản đồ thanh ghi Avalon-MM (Word-addressed `avs_address[3:0]`, 32-bit)

| Địa chỉ | Tên thanh ghi | Quyền | Mặc định | Mô tả |
|:---:|---|:---:|---:|---|
| `0x0` | `CTRL` | R/W | `0x0` | `bit[0]`: `bypass`; `bit[1]`: `commit` (đặt 1 để chờ cập nhật ở `vsync`, tự xóa sau khi nạp); `bit[2]`: `force_update` (nạp ngay lập tức) |
| `0x1`–`0x9` | `C00`–`C22` | R/W | Ma trận đơn vị | 9 hệ số ma trận 3×3 có dấu định dạng Q4.12 (`1.0 = 4096`) |
| `0xA`–`0xC` | `OFF_R/G/B` | R/W | `0` | 3 hệ số bù offset 10-bit có dấu (`[-512, +511]`) |
| `0xD` | `IP_ID` | R | `0xCC010001` | Mã nhận diện lõi IP v1.0 |

### 4.2. So sánh tài nguyên & hiệu năng trên Cyclone V `5CSXFC6D6F31C6`

| Hạng mục | `color_correction_core` (Lõi thuần) | `color_correction_avalon` (Avalon-MM + Shadow) | Ghi chú |
|---|---:|---:|---|
| **I/O Pins** | 231 / 499 (46%) | **126 / 499 (25%)** | **Giảm 45.5%** số chân I/O |
| **Logic (ALMs)** | 120 / 41,910 (< 1%) | **222 / 41,910 (< 1%)** | Vẫn chiếm < 1% FPGA |
| **Registers (FFs)** | 320 | **525** | Thêm cặp Shadow + Active Registers |
| **DSP Blocks** | 6 / 112 (5%) | **6 / 112 (5%)** | Không tốn thêm DSP |
| **BRAM** | 0 / 553 (0%) | **0 / 553 (0%)** | Không dùng RAM nội bộ |
| **$f_{\max}$ (Slow 85°C)** | 279.56 MHz | **166.44 MHz** | Đạt chuẩn 1080p@60fps (148.5 MHz) |
| **$f_{\max}$ (Slow 0°C)** | 267.88 MHz | **165.62 MHz** | Setup Slack = **+0.696 ns**, Hold = **+0.077 ns** (**MET**) |

### 4.3. So sánh 3 thế hệ IP trên Cyclone V `5CSXFC6D6F31C6` (Bao gồm `isp_awb_pipeline_12b`)

Phiên bản hoàn chỉnh nhất (`src/isp_awb_pipeline_12b.v`, gồm `Degamma 8→12b` + `Robust AWB + IIR` + `CCM 12-bit` + `Gamma 12→8b`, `IP_ID = 0xCC040001`, latency 6 chu kỳ) đã được tổng hợp bằng `quartus/build_isp12b.tcl` ở chế độ `HIGH PERFORMANCE EFFORT` với ràng buộc 148.5 MHz:

| Hạng mục | `color_correction_core` (Lõi thuần) | `color_correction_avalon` (Avalon-MM v1) | `isp_awb_pipeline_12b` (12b Mini-ISP + Robust AWB) |
|---|---:|---:|---:|
| **I/O Pins** | 231 / 499 (46%) | 126 / 499 (25%) | **127 / 499 (25%)** |
| **Logic (ALMs)** | 120 / 41,910 (< 1%) | 222 / 41,910 (< 1%) | **1,002 / 41,910 (2%)** |
| **Registers (FFs)** | 320 | 525 | **1,826** |
| **DSP Blocks** | 6 / 112 (5%) | 6 / 112 (5%) | **6 / 112 (5%)** *(AWB + IIR dùng 0 DSP)* |
| **M10K BRAM Blocks** | 0 / 553 (0%) | 0 / 553 (0%) | **15 / 553 (3%)** *(107,520 bits / 2%)* |
| **$f_{\max}$ (Slow 85°C)** | 279.56 MHz | 166.44 MHz | **166.09 MHz** |
| **$f_{\max}$ (Slow 0°C)** | 267.88 MHz | 165.62 MHz | **166.39 MHz** |
| **Worst Setup Slack @ 148.5 MHz** | +3.001 ns (**MET**) | +0.696 ns (**MET**) | **+0.713 ns** (Slow 85°C) / **+0.724 ns** (Slow 0°C) — **MET 4/4 góc** |
| **Worst Hold Slack @ 148.5 MHz** | +0.150 ns (**MET**) | +0.077 ns (**MET**) | **+0.107 ns** (Fast 0°C) — **MET 4/4 góc** |

> **Nhận xét kỹ thuật:** Toàn bộ khối Degamma/Gamma 12-bit (`15 M10K`), bộ lọc điểm ảnh ngoại lai, bộ chia tuần tự 13 chu kỳ và bộ lọc mượt IIR đều không tiêu tốn thêm khối DSP nào (giữ nguyên **6 DSP**), chỉ chiếm **2% ALM** và đạt **$f_{\max} = 166.09\text{ MHz}$**, đáp ứng chuẩn **Full HD 1080p@60fps (148.5 MHz)** ở cả 4 góc nhiệt độ/điện áp.

---

## 5. Mô phỏng hậu tổng hợp (Post-Fit Gate-Level Simulation trên ModelSim 10.5b)

Sau khi Place & Route trên Cyclone V, netlist mức cổng vật lý (`.vo` gồm các phần tử thực tế `cyclonev_lcell_comb`, `dffeas`, `cyclonev_mac` DSP) được xuất qua `quartus_eda` và mô phỏng lại bằng **ModelSim-Altera Starter Edition 10.5b** trên đúng các testbench tự kiểm tra của RTL:

- **Lõi thuần (`color_correction_core.vo` + `tb/color_correction_core_tb.v`):**
  - Kết quả: **`=== ALL COLOR CORRECTION IP CORE TESTS PASSED ===` (0 Errors)** — khớp 100% với mô phỏng RTL trên cả 6 kịch bản (*Identity, Gain+Offset, Bypass, Full 3×3 CCM, Clamp_Sat, Stream 1 pixel/clock*).
- **Phiên bản Avalon-MM (`color_correction_avalon.vo` + `tb/color_correction_avalon_tb.v`):**
  - Kết quả: **`=== ALL AVALON-MM + SHADOW REGISTER TESTS PASSED ===` (0 Errors)** — khớp 100% chức năng ghi/đọc Avalon-MM và cập nhật chống xé hình tại cạnh `vsync`.

> **Lưu ý kỹ thuật (Cyclone V):** Với dòng FPGA 28nm Cyclone V, Intel quy chuẩn quy trình sign-off là **Post-Fit Gate-Level Functional Simulation (`.vo`) + TimeQuest Static Timing Analysis (STA)** (thay cho `.sdo` gate-level timing simulation cũ). Cả hai bước đều đạt 100% với **0 Errors**.

---

## 6. Cách chạy lại tổng hợp & mô phỏng hậu tổng hợp
```powershell
cd D:\Tool\IcarusVerilog\Project\DoAnMonHoc\quartus
# 1. Tổng hợp lõi thuần, phiên bản Avalon-MM & 12-bit Mini-ISP + Robust AWB:
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_quartus.tcl
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_avalon.tcl
D:\Tool\Quartus\18.1\quartus\bin64\quartus_sh.exe -t build_isp12b.tcl

# 2. Chạy Gate-Level Simulation trên ModelSim 10.5b (từ thư mục DoAnMonHoc/):
cd D:\Tool\IcarusVerilog\Project\DoAnMonHoc
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_gls.do
D:\Tool\Quartus\18.1\modelsim_ase\win32aloem\vsim.exe -c -do quartus/run_modelsim_avalon_gls.do
```
Hoặc mở trực tiếp `quartus\color_correction_core.qpf` / `quartus\color_correction_avalon.qpf` trong giao diện **Quartus Prime Lite 18.1** để xem **RTL Viewer**, **Technology Map Viewer**, **Chip Planner** và **Timing Analyzer**.
