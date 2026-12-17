`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_isp_12b_image_sim
// Description:
//   Streams an image (sim/isp12b_input_pixels.hex) through isp_awb_pipeline_12b
//   (with en_awb=0) configured via Avalon-MM from sim/isp12b_cfg.txt, and writes
//   hardware-processed pixels to sim/isp12b_output_pixels.hex.
// =============================================================================
module tb_isp_12b_image_sim;

    reg clk;
    reg rst_n;

    reg  [4:0]  avs_address;
    reg         avs_write;
    reg         avs_read;
    reg  [31:0] avs_writedata;
    wire [31:0] avs_readdata;

    reg        valid_in;
    reg        hsync_in;
    reg        vsync_in;
    reg  [7:0] r_in, g_in, b_in;

    wire       valid_out;
    wire       hsync_out;
    wire       vsync_out;
    wire [7:0] r_out, g_out, b_out;

    isp_awb_pipeline_12b dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .avs_address   (avs_address),
        .avs_write     (avs_write),
        .avs_read      (avs_read),
        .avs_writedata (avs_writedata),
        .avs_readdata  (avs_readdata),
        .valid_in      (valid_in),
        .hsync_in      (hsync_in),
        .vsync_in      (vsync_in),
        .r_in          (r_in),
        .g_in          (g_in),
        .b_in          (b_in),
        .valid_out     (valid_out),
        .hsync_out     (hsync_out),
        .vsync_out     (vsync_out),
        .r_out         (r_out),
        .g_out         (g_out),
        .b_out         (b_out)
    );

    always #5 clk = ~clk;

    integer cfg_fd, in_fd, out_fd;
    integer width, height, total_pixels;
    integer bypass_i, en_deg_i, en_gam_i;
    integer ic00, ic01, ic02, ic10, ic11, ic12, ic20, ic21, ic22;
    integer ioff_r, ioff_g, ioff_b;
    integer scan_ret;
    integer x, y;
    integer out_count;
    reg [23:0] px_hex;
    reg [31:0] ctrl_val;

    task avs_wr;
        input [4:0]  addr;
        input [31:0] data;
        begin
            @(negedge clk);
            avs_address   = addr;
            avs_writedata = data;
            avs_write     = 1'b1;
            avs_read      = 1'b0;
            @(posedge clk);
            #1;
            avs_write     = 1'b0;
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && valid_out) begin
            $fwrite(out_fd, "%02x%02x%02x\n", r_out, g_out, b_out);
            out_count = out_count + 1;
        end
    end

    initial begin
        clk           = 1'b0;
        rst_n         = 1'b0;
        avs_address   = 5'h00;
        avs_write     = 1'b0;
        avs_read      = 1'b0;
        avs_writedata = 32'd0;
        valid_in      = 1'b0;
        hsync_in      = 1'b0;
        vsync_in      = 1'b0;
        r_in          = 8'd0;
        g_in          = 8'd0;
        b_in          = 8'd0;
        out_count     = 0;

        cfg_fd = $fopen("sim/isp12b_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/isp12b_cfg.txt");
            $finish;
        end
        scan_ret = $fscanf(cfg_fd, "%d %d %d %d %d\n", width, height, bypass_i, en_deg_i, en_gam_i);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic00, ic01, ic02);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic10, ic11, ic12);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic20, ic21, ic22);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ioff_r, ioff_g, ioff_b);
        $fclose(cfg_fd);

        total_pixels = width * height;
        in_fd  = $fopen("sim/isp12b_input_pixels.hex", "r");
        out_fd = $fopen("sim/isp12b_output_pixels.hex", "w");
        if (in_fd == 0 || out_fd == 0) begin
            $display("ERROR: Cannot open pixel input/output files.");
            $finish;
        end

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        avs_wr(5'h01, ic00 & 32'h0000_FFFF);
        avs_wr(5'h02, ic01 & 32'h0000_FFFF);
        avs_wr(5'h03, ic02 & 32'h0000_FFFF);
        avs_wr(5'h04, ic10 & 32'h0000_FFFF);
        avs_wr(5'h05, ic11 & 32'h0000_FFFF);
        avs_wr(5'h06, ic12 & 32'h0000_FFFF);
        avs_wr(5'h07, ic20 & 32'h0000_FFFF);
        avs_wr(5'h08, ic21 & 32'h0000_FFFF);
        avs_wr(5'h09, ic22 & 32'h0000_FFFF);
        avs_wr(5'h0A, ioff_r & 32'h0000_03FF);
        avs_wr(5'h0B, ioff_g & 32'h0000_03FF);
        avs_wr(5'h0C, ioff_b & 32'h0000_03FF);

        // force_update=1 (bit2), en_degamma (bit3), en_gamma (bit4), bypass (bit0), en_awb=0
        ctrl_val = 32'h0000_0004 | (en_gam_i[0] << 4) | (en_deg_i[0] << 3) | bypass_i[0];
        avs_wr(5'h00, ctrl_val);

        for (y = 0; y < height; y = y + 1) begin
            for (x = 0; x < width; x = x + 1) begin
                scan_ret = $fscanf(in_fd, "%h\n", px_hex);
                @(negedge clk);
                valid_in = 1'b1;
                hsync_in = 1'b1;
                vsync_in = 1'b0;
                r_in     = px_hex[23:16];
                g_in     = px_hex[15:8];
                b_in     = px_hex[7:0];
            end
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            vsync_in = 1'b0;
            r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
            @(negedge clk);
        end

        repeat (10) @(posedge clk);
        $fclose(in_fd);
        $fclose(out_fd);

        if (out_count == total_pixels)
            $display("SIM_OK: Processed %0d pixels (%0dx%0d) through isp_awb_pipeline_12b.",
                     out_count, width, height);
        else
            $display("SIM_ERROR: Expected %0d pixels, captured %0d.", total_pixels, out_count);

        $finish;
    end

endmodule
