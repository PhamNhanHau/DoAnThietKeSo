# DoAnMonHoc — Color Correction IP Core

Đồ án môn học thiết kế lõi IP phần cứng **Color Correction Matrix (CCM)** bằng Verilog cho xử lý ảnh/video thời gian thực trên FPGA (Camera → FPGA → HDMI).

## Cấu trúc thư mục

- `src/color_correction_core.v`: Lõi IP hiệu chỉnh màu 3x3 dạng pipeline 3 tầng (Q4.12 fixed-point, offset, làm tròn, bão hòa `[0, 255]`, chế độ `bypass`).
- `tb/color_correction_core_tb.v`: Testbench tự động kiểm tra 6 kịch bản (Identity, Gain+Offset, Bypass, Full 3x3 CCM, Overflow/Underflow Clamping, Streaming 1 pixel/clock).
- `sim/`: Chứa file biên dịch `.vvp` và file dạng sóng `.vcd`.
- `docs/architecture.md`: Tài liệu kiến trúc sơ bộ (sơ đồ hệ thống, công thức toán học, pipeline 3 tầng, lộ trình tích hợp FPGA).

## Cách biên dịch và mô phỏng (Icarus Verilog + GTKWave)

Mở PowerShell tại thư mục `DoAnMonHoc`:

```powershell
iverilog -o sim\color_correction_core.vvp src\color_correction_core.v tb\color_correction_core_tb.v
vvp sim\color_correction_core.vvp
gtkwave sim\color_correction_core.vcd
```
