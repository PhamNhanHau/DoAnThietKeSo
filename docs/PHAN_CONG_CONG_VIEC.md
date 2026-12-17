# Phân Công Công Việc Nhóm (3 Thành Viên)

**Đề tài:** Color Correction Matrix (CCM) 3×3 IP Core & 12-bit Linear-Light Mini-ISP with Robust AWB on Intel Cyclone V FPGA (`5CSXFC6D6F31C6` — DE10-Standard)

---

## 1. Danh sách thành viên

| STT | Họ và tên | MSSV | Vai trò chính | Tỷ lệ đóng góp |
| :---: | :--- | :--- | :--- | :---: |
| 1 | *[Điền họ và tên Thành viên 1]* | *[MSSV 1]* | Trưởng nhóm — Kiến trúc RTL & Khối xử lý màu (CCM + Linear-Light 12-bit) | **34%** |
| 2 | *[Điền họ và tên Thành viên 2]* | *[MSSV 2]* | Thiết kế giao tiếp SoC (Avalon-MM) & Khối Robust AWB + IIR | **33%** |
| 3 | *[Điền họ và tên Thành viên 3]* | *[MSSV 3]* | Kiểm chứng (Verification), Thực nghiệm Ảnh/Video & Tổng hợp FPGA | **33%** |

---

## 2. Bảng phân công chi tiết & Sản phẩm bàn giao

| Thành viên | Nhiệm vụ cụ thể | Mã nguồn / Tài liệu phụ trách | Đóng góp |
| :--- | :--- | :--- | :---: |
| **Thành viên 1**<br>*(Trưởng nhóm)* | • Thiết kế chuẩn số học dấu phẩy tĩnh **Q4.12** (`signed [15:0]`, `1.0 = 4096`) và offset 10-bit có dấu.<br>• Thiết kế lõi **CCM 3×3** pipeline 3 tầng (độ trễ 3 chu kỳ, thông lượng `1 pixel/clock`) và bản nâng cấp 12-bit.<br>• Xây dựng bảng tra **LUT Degamma `8→12-bit`** và **Gamma `12→8-bit`**, tối ưu giữ nguyên `6 DSP`, tổng độ trễ pipeline 6 chu kỳ.<br>• Viết nội dung **Chương 1**, **Chương 2** và mục **Linear-Light 12-bit (Chương 5)**. | • [`color_correction_core.v`](../src/color_correction_core.v)<br>• [`color_correction_core_12b.v`](../src/color_correction_core_12b.v)<br>• [`lut_srgb_degamma_12b.v`](../src/lut_srgb_degamma_12b.v)<br>• [`lut_srgb_gamma_12b.v`](../src/lut_srgb_gamma_12b.v) | **34%** |
| **Thành viên 2** | • Thiết kế giao tiếp bus **Avalon-MM** 14 thanh ghi 32-bit và cơ chế **Double-Buffer Shadow Register** đồng bộ `vsync` chống xé hình, giảm `45.5%` chân I/O (`231 → 126` chân).<br>• Thiết kế thuật toán **Robust Gray World AWB**: lọc ngưỡng loại pixel quá tối/cháy sáng, bộ chia tuần tự 13 chu kỳ tốn `0 DSP`, bộ lọc làm mượt **IIR** theo `iir_shift`.<br>• Tích hợp toàn bộ hệ thống **Mini-ISP 12-bit** (`IP_ID = 32'hCC04_0001`).<br>• Viết nội dung **Chương 3** và mục **Robust AWB (Chương 5)**. | • [`color_correction_avalon.v`](../src/color_correction_avalon.v)<br>• [`awb_robust_gray_world.v`](../src/awb_robust_gray_world.v)<br>• [`isp_awb_pipeline_12b.v`](../src/isp_awb_pipeline_12b.v) | **33%** |
| **Thành viên 3** | • Xây dựng hệ thống testbench Verilog (**Icarus Verilog**) và mô hình chuẩn (**Golden Reference**) Python/OpenCV kiểm tra bit-exact (`0` lỗi trên ảnh thật; `PSNR 59.07–68.32 dB`; video demo 60 frame *Big Buck Bunny © Blender Foundation, CC BY 3.0*).<br>• Tổng hợp, Place & Route trên **Quartus 18.1** cho **Cyclone V `5CSXFC6D6F31C6`** (`1,002 ALMs (2%)`, `6 DSP (5%)`, `15 M10K BRAM (3%)`).<br>• Thực hiện 4 vòng **Timing Closure** nâng $f_{\max}$ từ `96.28 → 166.09 MHz` (đạt chuẩn `1080p@60fps — 148.5 MHz` ở cả 4 góc nhiệt độ/điện áp).<br>• Chạy mô phỏng sau bố trí **Post-Fit Gate-Level (`.vo`)** trên **ModelSim 10.5b** (`0 Errors`).<br>• Viết nội dung **Chương 4**, đánh giá **Chương 5** và biên tập báo cáo tổng hợp. | • [`build_isp12b.tcl`](../quartus/build_isp12b.tcl)<br>• [`PROGRESS.md`](PROGRESS.md)<br>• [`fpga_synthesis_report.md`](fpga_synthesis_report.md)<br>• [`BaoCao_DoAn_ColorCorrectionIP.docx`](../documents/BaoCao_DoAn_ColorCorrectionIP.docx)<br>• [`BaoCao_DoAn_ColorCorrectionIP.pdf`](../documents/BaoCao_DoAn_ColorCorrectionIP.pdf) | **33%** |

---

## 3. Phân chia thuyết trình & Trả lời phản biện khi bảo vệ

| Thành viên | Phần trình bày (2–3 phút/người) | Trọng tâm câu hỏi phản biện phụ trách |
| :--- | :--- | :--- |
| **Thành viên 1** | Giới thiệu bài toán, lý do chọn FPGA thay CPU/GPU, kiến trúc lõi CCM 3×3 Q4.12 và nguyên lý xử lý màu tuyến tính 12-bit Linear-Light (Degamma/Gamma). | Độ chính xác vùng tối 12-bit, lựa chọn Q4.12 và offset 10-bit có dấu, tối ưu tài nguyên `6 DSP`, độ trễ 6 chu kỳ. |
| **Thành viên 2** | Giao tiếp Avalon-MM 14 thanh ghi, Shadow Register đồng bộ `vsync` chống tearing, thuật toán Robust Gray World AWB, bộ chia 0-DSP và lọc IIR. | Cơ chế chống xé hình khi đổi hệ số giữa khung hình, trường hợp Gray World sai lệch, ý nghĩa hệ số `iir_shift`. |
| **Thành viên 3** | Quy trình kiểm chứng bit-exact (Icarus Verilog + Python), kết quả thực nghiệm ảnh/video AWB động, tài nguyên Cyclone V, 4 vòng Timing Closure (`166.09 MHz`), Gate-Level Simulation và hướng tích hợp DE10-Standard. | Phương pháp đo PSNR & kiểm tra bit-exact, quá trình tối ưu timing `96.28 → 166.09 MHz`, kịch bản triển khai thực tế lên kit DE10-Standard. |

---

## 4. Tổng kết tiến độ hoàn thành

| Hạng mục | Người phụ trách | Trạng thái |
| :--- | :--- | :---: |
| Thiết kế RTL lõi CCM 3×3 & Linear-Light 12-bit | Thành viên 1 | **100% Hoàn thành** |
| Thiết kế Avalon-MM Shadow Register & Robust AWB + IIR | Thành viên 2 | **100% Hoàn thành** |
| Kiểm chứng bit-exact, thực nghiệm ảnh/video & Timing Closure FPGA | Thành viên 3 | **100% Hoàn thành** |
| Báo cáo Word/PDF & đồng bộ mã nguồn GitHub | Cả nhóm | **100% Hoàn thành** |
