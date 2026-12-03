# Kiến Trúc Sơ Bộ: Color Correction IP Core (Lõi IP Hiệu Chỉnh Màu Sắc)

## 1. Tổng quan hệ thống trên FPGA

Hệ thống xử lý video thời gian thực gồm 3 phần chính:

```mermaid
flowchart LR
    CAM["Cảm biến hình ảnh<br/>(OV5640 / OV7670 / MIPI CSI)"] --> RX["Capture & Demosaic<br/>(RAW/RGB565 -> RGB888)"]
    RX --> CCM["Color Correction IP Core<br/>(Ma trận 3x3 + Offset)"]
    CFG["Thanh ghi cấu hình<br/>(AXI-Lite / I2C / Switch)"] --> CCM
    CCM --> TX["HDMI TX Encoder<br/>(TMDS / RGB2DVI)"]
    TX --> MON["Màn hình HDMI"]
```

## 2. Cơ sở toán học

Khối **Color Correction Matrix (CCM)** thực hiện phép biến đổi tuyến tính kết hợp bù mức đen/độ sáng (offset) trên từng điểm ảnh RGB 8-bit:

$$
\begin{bmatrix} R_{out} \\ G_{out} \\ B_{out} \end{bmatrix} =
\begin{bmatrix} c_{00} & c_{01} & c_{02} \\ c_{10} & c_{11} & c_{12} \\ c_{20} & c_{21} & c_{22} \end{bmatrix}
\begin{bmatrix} R_{in} \\ G_{in} \\ B_{in} \end{bmatrix} +
\begin{bmatrix} o_R \\ o_G \\ o_B \end{bmatrix}
$$

- **Định dạng số dấu phẩy tĩnh (Fixed-point Q4.12)** cho 9 hệ số $c_{ij}$:
  - Độ rộng: **16-bit có dấu (`signed [15:0]`)** — 1 bit dấu, 3 bit phần nguyên, 12 bit phần thập phân.
  - Giá trị $1.0$ tương ứng với $2^{12} = 4096$.
  - Phạm vi biểu diễn: $[-8.0, +7.99975]$, độ phân giải $\approx 0.000244$.
  - Phù hợp trực tiếp với khối **DSP48** trên FPGA (Xilinx Artix-7 / Zynq-7000 / Intel Cyclone).
- **Offset (`offset_r`, `offset_g`, `offset_b`)**:
  - Độ rộng: **10-bit có dấu (`signed [9:0]`)**, phạm vi $[-512, +511]$.
- **Làm tròn và bão hòa (Rounding & Clamping)**:
  - Cộng hằng số $2048$ ($0.5$ theo Q4.12) trước khi dịch phải 12 bit để làm tròn chuẩn (`round-to-nearest`).
  - Kẹp kết quả về dải $[0, 255]$ để tránh tràn số (wrap-around) gây sai màu.

## 3. Kiến trúc Pipeline 3 tầng (3-Stage Pipeline)

Để đạt thông lượng **1 pixel/clock** (đáp ứng Full HD 1080p@60fps với pixel clock 148.5 MHz), IP Core được chia làm 3 tầng pipeline:

```mermaid
flowchart LR
    IN["RGB888 + valid/hsync/vsync"] --> S1["Stage 1: Multiply<br/>9x (16b signed * 9b signed)"]
    S1 --> S2["Stage 2: Accumulate<br/>Cộng 3 tích + Offset + Round(+2048)"]
    S2 --> S3["Stage 3: Shift & Clamp<br/>Dịch phải 12 bit, kẹp [0, 255]<br/>+ Mux Bypass"]
    S3 --> OUT["RGB888_out + valid/hsync/vsync<br/>(Latency = 3 cycles)"]
```

- **Độ trễ (Latency)**: đúng **3 chu kỳ clock**.
- **Thông lượng (Throughput)**: **1 pixel/clock** liên tục.
- **Chế độ Bypass (`bypass = 1`)**: bỏ qua phép nhân ma trận, đưa thẳng pixel gốc ra đầu ra (vẫn giữ đúng độ trễ 3 clock) để so sánh trực tiếp trước/sau trên màn hình HDMI.

## 4. Hướng phát triển tiếp theo cho Đồ án

1. **Thêm giao tiếp cấu hình thanh ghi (AXI4-Lite hoặc UART/I2C)** để đổi ma trận màu động (tăng tương phản, tăng độ bão hòa, cân bằng trắng, chế độ ấm/lạnh) ngay khi đang chạy trên FPGA.
2. **Mô phỏng với ảnh thật (`.ppm` / `.hex`)**: viết script Python chuyển ảnh thật thành file `.hex` cho testbench Verilog xử lý, rồi chuyển ngược lại thành ảnh PNG để so sánh trực quan trước/sau.
3. **Tích hợp trên board FPGA** (ví dụ: Zybo Z7, Arty Z7, PYNQ-Z2, hoặc DE10-Lite/DE1-SoC): nối khối `color_correction_core` vào pipeline Camera → FPGA → HDMI và tổng hợp (Synthesis/Implementation) để đánh giá tài nguyên (LUT, FF, DSP48) và tần số tối đa $f_{\max}$.
