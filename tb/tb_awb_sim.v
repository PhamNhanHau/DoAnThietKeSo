`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_awb_sim
// Description:
//   Closed-loop 2-frame Auto White Balance simulation on isp_awb_pipeline:
//     - Frame 0: streams input image so awb_gray_world accumulates statistics,
//                then pulses vsync_in and waits 60 clocks for hardware divider.
//     - Frame 1: re-streams the same image with the newly computed hardware
//                AWB gains active, capturing Frame 1 outputs to
//                sim/awb_output_pixels.hex.
// =============================================================================
module tb_awb_sim;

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

    isp_awb_pipeline dut (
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
    integer width, height;
    integer en_deg_i, en_gam_i;
    integer scan_ret;
    integer x, y;
    integer out_count;
    reg     capture_en;
    reg [23:0] px_hex;
    reg [31:0] ctrl_val;
    reg [31:0] gr, gg, gb;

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

    task avs_rd;
        input  [4:0]  addr;
        output [31:0] data;
        begin
            @(negedge clk);
            avs_address = addr;
            avs_read    = 1'b1;
            avs_write   = 1'b0;
            @(posedge clk);
            #1;
            avs_read    = 1'b0;
            data        = avs_readdata;
        end
    endtask

    task stream_one_frame;
        begin
            in_fd = $fopen("sim/awb_input_pixels.hex", "r");
            if (in_fd == 0) begin
                $display("ERROR: Cannot open sim/awb_input_pixels.hex");
                $finish;
            end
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
            $fclose(in_fd);
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && capture_en && valid_out) begin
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
        capture_en    = 1'b0;
        out_count     = 0;

        cfg_fd = $fopen("sim/awb_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/awb_cfg.txt");
            $finish;
        end
        scan_ret = $fscanf(cfg_fd, "%d %d %d %d\n", width, height, en_deg_i, en_gam_i);
        $fclose(cfg_fd);

        out_fd = $fopen("sim/awb_output_pixels.hex", "w");
        if (out_fd == 0) begin
            $display("ERROR: Cannot open sim/awb_output_pixels.hex");
            $finish;
        end

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Enable AWB (bit5=1), force_update (bit2=1), Degamma (bit3), Gamma (bit4)
        ctrl_val = 32'h0000_0024 | (en_gam_i[0] << 4) | (en_deg_i[0] << 3);
        avs_wr(5'h00, ctrl_val);

        // Frame 0: accumulate statistics
        stream_one_frame();
        repeat (5) @(posedge clk);

        // Pulse vsync_in in vertical blanking & wait 60 cycles for divider
        @(negedge clk); vsync_in = 1'b1;
        @(posedge clk);
        @(negedge clk); vsync_in = 1'b0;
        repeat (60) @(posedge clk);

        avs_rd(5'h14, gr);
        avs_rd(5'h15, gg);
        avs_rd(5'h16, gb);
        $display("AWB_GAINS: gain_r=%0d gain_g=%0d gain_b=%0d", $signed(gr), $signed(gg), $signed(gb));

        // Frame 1: stream again with computed AWB gains active and capture output
        capture_en = 1'b1;
        stream_one_frame();
        repeat (10) @(posedge clk);
        capture_en = 1'b0;

        $fclose(out_fd);
        $display("SIM_OK: Captured %0d Frame-1 pixels (%0dx%0d).", out_count, width, height);
        $finish;
    end

endmodule
