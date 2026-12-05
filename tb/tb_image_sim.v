`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_image_sim
// Description:
//   Streams a real image (sim/input_pixels.hex) through color_correction_core
//   at 1 pixel/clock with realistic valid/hsync/vsync timing, and writes the
//   hardware-processed pixels to sim/output_pixels.hex.
//
// Config file format (sim/img_cfg.hex, decimal values):
//   width height bypass
//   c00 c01 c02
//   c10 c11 c12
//   c20 c21 c22
//   offset_r offset_g offset_b
// =============================================================================
module tb_image_sim;

    reg clk;
    reg rst_n;
    reg bypass;

    reg        valid_in;
    reg        hsync_in;
    reg        vsync_in;
    reg  [7:0] r_in, g_in, b_in;

    reg signed [15:0] c00, c01, c02;
    reg signed [15:0] c10, c11, c12;
    reg signed [15:0] c20, c21, c22;

    reg signed [9:0]  offset_r, offset_g, offset_b;

    wire       valid_out;
    wire       hsync_out;
    wire       vsync_out;
    wire [7:0] r_out, g_out, b_out;

    color_correction_core dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .bypass    (bypass),
        .valid_in  (valid_in),
        .hsync_in  (hsync_in),
        .vsync_in  (vsync_in),
        .r_in      (r_in),
        .g_in      (g_in),
        .b_in      (b_in),
        .c00       (c00), .c01(c01), .c02(c02),
        .c10       (c10), .c11(c11), .c12(c12),
        .c20       (c20), .c21(c21), .c22(c22),
        .offset_r  (offset_r),
        .offset_g  (offset_g),
        .offset_b  (offset_b),
        .valid_out (valid_out),
        .hsync_out (hsync_out),
        .vsync_out (vsync_out),
        .r_out     (r_out),
        .g_out     (g_out),
        .b_out     (b_out)
    );

    // 148.5 MHz pixel clock (~6.734 ns -> use 10ns for clean simulation timestamps)
    always #5 clk = ~clk;

    integer cfg_fd, in_fd, out_fd;
    integer width, height, total_pixels;
    integer bypass_i;
    integer ic00, ic01, ic02, ic10, ic11, ic12, ic20, ic21, ic22;
    integer ioff_r, ioff_g, ioff_b;
    integer scan_ret;
    integer x, y;
    integer out_count;
    reg [23:0] px_hex;

    // Capture every valid output pixel on rising clock edge
    always @(posedge clk) begin
        if (rst_n && valid_out) begin
            $fwrite(out_fd, "%02x%02x%02x\n", r_out, g_out, b_out);
            out_count = out_count + 1;
        end
    end

    initial begin
        clk      = 1'b0;
        rst_n    = 1'b0;
        bypass   = 1'b0;
        valid_in = 1'b0;
        hsync_in = 1'b0;
        vsync_in = 1'b0;
        r_in     = 8'd0;
        g_in     = 8'd0;
        b_in     = 8'd0;
        out_count = 0;

        // Open config file
        cfg_fd = $fopen("sim/img_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/img_cfg.txt");
            $finish;
        end

        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", width, height, bypass_i);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic00, ic01, ic02);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic10, ic11, ic12);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic20, ic21, ic22);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ioff_r, ioff_g, ioff_b);
        $fclose(cfg_fd);

        total_pixels = width * height;
        bypass   = bypass_i[0];
        c00 = ic00[15:0]; c01 = ic01[15:0]; c02 = ic02[15:0];
        c10 = ic10[15:0]; c11 = ic11[15:0]; c12 = ic12[15:0];
        c20 = ic20[15:0]; c21 = ic21[15:0]; c22 = ic22[15:0];
        offset_r = ioff_r[9:0];
        offset_g = ioff_g[9:0];
        offset_b = ioff_b[9:0];

        in_fd  = $fopen("sim/input_pixels.hex", "r");
        out_fd = $fopen("sim/output_pixels.hex", "w");
        if (in_fd == 0 || out_fd == 0) begin
            $display("ERROR: Cannot open pixel hex files.");
            $finish;
        end

        // Release reset
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Stream frame row by row (1 pixel/clock during active line, 2 blanking clocks per line)
        for (y = 0; y < height; y = y + 1) begin
            for (x = 0; x < width; x = x + 1) begin
                scan_ret = $fscanf(in_fd, "%h\n", px_hex);
                @(negedge clk);
                valid_in = 1'b1;
                hsync_in = 1'b1;
                vsync_in = (y == 0) ? 1'b1 : 1'b0;
                r_in     = px_hex[23:16];
                g_in     = px_hex[15:8];
                b_in     = px_hex[7:0];
            end
            // Short horizontal blanking (2 clocks)
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            vsync_in = 1'b0;
            r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
            @(negedge clk);
        end

        // Flush 3-stage pipeline
        repeat (6) @(posedge clk);

        $fclose(in_fd);
        $fclose(out_fd);

        if (out_count == total_pixels) begin
            $display("SIM_OK: Processed %0d pixels (%0dx%0d) through color_correction_core.",
                     out_count, width, height);
        end else begin
            $display("SIM_ERROR: Expected %0d pixels, captured %0d.", total_pixels, out_count);
        end

        $finish;
    end

endmodule
