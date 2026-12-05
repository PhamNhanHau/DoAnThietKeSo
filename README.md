# DoAnMonHoc — Color Correction IP Core

Đồ án môn học thiết kế lõi IP phần cứng **Color Correction Matrix (CCM)** bằng Verilog cho xử lý ảnh/video thời gian thực trên FPGA (Camera → FPGA → HDMI).

## Cấu trúc thư mục

- `src/color_correction_core.v`: Lõi IP hiệu chỉnh màu 3x3 dạng pipeline 3 tầng (Q4.12 fixed-point, offset, làm tròn, bão hòa `[0, 255]`, chế độ `bypass`).
- `tb/color_correction_core_tb.v`: Testbench tự động kiểm tra 6 kịch bản chức năng.
- `tb/tb_image_sim.v`: Testbench bơm ảnh thật (`.hex`) qua lõi IP ở tốc độ 1 pixel/clock kèm `valid`/`hsync`/`vsync`.
- `scripts/run_image_experiment.py`: Script Python (không cần cài thêm thư viện ngoài) chạy thực nghiệm ảnh thật qua Icarus Verilog, xuất ảnh PNG so sánh trước/sau và tính chỉ số **Bit-Exact / MAE / MaxErr / PSNR (dB)** so với Golden Model `float64`.
- `sim/`: Chứa file biên dịch `.vvp`, dạng sóng `.vcd`, và thư mục kết quả `sim/results/*.png`.
- `docs/architecture.md`: Tài liệu kiến trúc sơ bộ (sơ đồ hệ thống, công thức toán học, pipeline 3 tầng, lộ trình tích hợp FPGA).

## Cách biên dịch và mô phỏng (Icarus Verilog + GTKWave)

### 1. Chạy Unit Test (6 kịch bản + sóng GTKWave)
Mở PowerShell tại thư mục `DoAnMonHoc`:

```powershell
iverilog -o sim\color_correction_core.vvp src\color_correction_core.v tb\color_correction_core_tb.v
vvp sim\color_correction_core.vvp
gtkwave sim\color_correction_core.vcd
```

### 2. Thực nghiệm trên ảnh thật (không cần board FPGA)
Chạy toàn bộ 5 preset (`white_balance`, `vivid`, `sepia`, `grayscale`, `bright_contrast`) trên ảnh ColorChecker tích hợp:

```powershell
python scripts\run_image_experiment.py --preset all
```

Hoặc chạy trên ảnh thật của riêng bạn (`.bmp`, `.ppm`, hoặc `.png`/`.jpg` nếu đã cài Pillow):

```powershell
python scripts\run_image_experiment.py --input path\to\image.bmp --preset white_balance
```

Ảnh kết quả và ảnh ghép so sánh Trước/Sau được lưu trong `sim\results\`.
