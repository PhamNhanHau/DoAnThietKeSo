`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_isp_image_sim
// Description:
//   Streams an image (sim/isp_input_pixels.hex) through isp_color_pipeline
//   configured via Avalon-MM from sim/isp_cfg.txt, and writes the
//   hardware-processed pixels to sim/isp_output_pixels.hex.
//
// Config file format (sim/isp_cfg.txt, decimal values):
//   width height bypass en_degamma en_gamma
//   c00 c01 c02
//   c10 c11 c12
//   c20 c21 c22
//   offset_r offset_g offset_b
// =============================================================================
module tb_isp_image_sim;

    reg clk;
    reg rst_n;

    reg  [3:0]  avs_address;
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

    isp_color_pipeline dut (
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
        input [3:0]  addr;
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
        avs_address   = 4'h0;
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

        cfg_fd = $fopen("sim/isp_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/isp_cfg.txt");
            $finish;
        end

        scan_ret = $fscanf(cfg_fd, "%d %d %d %d %d\n", width, height, bypass_i, en_deg_i, en_gam_i);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic00, ic01, ic02);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic10, ic11, ic12);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ic20, ic21, ic22);
        scan_ret = $fscanf(cfg_fd, "%d %d %d\n", ioff_r, ioff_g, ioff_b);
        $fclose(cfg_fd);

        total_pixels = width * height;

        in_fd  = $fopen("sim/isp_input_pixels.hex", "r");
        out_fd = $fopen("sim/isp_output_pixels.hex", "w");
        if (in_fd == 0 || out_fd == 0) begin
            $display("ERROR: Cannot open ISP pixel hex files.");
            $finish;
        end

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Configure Avalon-MM registers
        avs_wr(4'h1, ic00);
        avs_wr(4'h2, ic01);
        avs_wr(4'h3, ic02);
        avs_wr(4'h4, ic10);
        avs_wr(4'h5, ic11);
        avs_wr(4'h6, ic12);
        avs_wr(4'h7, ic20);
        avs_wr(4'h8, ic21);
        avs_wr(4'h9, ic22);
        avs_wr(4'hA, ioff_r);
        avs_wr(4'hB, ioff_g);
        avs_wr(4'hC, ioff_b);

        ctrl_val = (en_gam_i[0] << 4) | (en_deg_i[0] << 3) | 32'h4 | bypass_i[0];
        avs_wr(4'h0, ctrl_val);

        // Stream frame row by row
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
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            vsync_in = 1'b0;
            r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
            @(negedge clk);
        end

        // Flush 5-cycle pipeline
        repeat (10) @(posedge clk);

        $fclose(in_fd);
        $fclose(out_fd);

        $display("SIM_OK: Processed %0d pixels (%0dx%0d) through isp_color_pipeline.", out_count, width, height);
        $finish;
    end

endmodule
