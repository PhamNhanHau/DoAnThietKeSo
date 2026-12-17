`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_awb_video_sim
// Description:
//   Streams a multi-frame RGB888 video (sim/awb_video_input.bin) through
//   isp_awb_pipeline_12b with Degamma, Gamma, and Robust Hardware AWB enabled.
//   Between frames, pulses vsync_in and waits 60 clocks for the 0-DSP divider
//   + IIR smoother, then reads AWB telemetry (0x13..0x16) via Avalon-MM and
//   logs per-frame gains to sim/awb_video_gains.txt.
// =============================================================================
module tb_awb_video_sim;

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

    integer cfg_fd, in_fd, out_fd, gain_fd;
    integer width, height, num_frames, en_filter_i, iir_shift_i;
    integer scan_ret;
    integer f, x, y, ch, out_count;
    reg [31:0] ctrl_val;
    reg [31:0] cnt_val, gr_val, gg_val, gb_val;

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

        cfg_fd = $fopen("sim/awb_video_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/awb_video_cfg.txt");
            $finish;
        end
        scan_ret = $fscanf(cfg_fd, "%d %d %d %d %d\n", width, height, num_frames, en_filter_i, iir_shift_i);
        $fclose(cfg_fd);

        in_fd   = $fopen("sim/awb_video_input.bin", "rb");
        out_fd  = $fopen("sim/awb_video_output.hex", "w");
        gain_fd = $fopen("sim/awb_video_gains.txt", "w");
        if (in_fd == 0 || out_fd == 0 || gain_fd == 0) begin
            $display("ERROR: Cannot open awb video input/output files.");
            $finish;
        end

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // CTRL: force_update=1 (bit2), en_degamma=1 (bit3), en_gamma=1 (bit4),
        //       en_awb=1 (bit5), en_awb_filter (bit6), iir_shift (bits 8:7)
        ctrl_val = 32'h0000_003C | (en_filter_i[0] << 6) | (iir_shift_i[1:0] << 7);
        avs_wr(5'h00, ctrl_val);

        for (f = 0; f < num_frames; f = f + 1) begin
            for (y = 0; y < height; y = y + 1) begin
                for (x = 0; x < width; x = x + 1) begin
                    @(negedge clk);
                    valid_in = 1'b1;
                    hsync_in = 1'b1;
                    vsync_in = 1'b0;
                    ch = $fgetc(in_fd); r_in = ch[7:0];
                    ch = $fgetc(in_fd); g_in = ch[7:0];
                    ch = $fgetc(in_fd); b_in = ch[7:0];
                end
                @(negedge clk);
                valid_in = 1'b0;
                hsync_in = 1'b0;
                vsync_in = 1'b0;
                r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
                @(negedge clk);
            end

            // Wait for 5-cycle pipeline flush, then pulse vsync for vertical blanking divider
            repeat (6) @(posedge clk);
            @(negedge clk); vsync_in = 1'b1;
            @(posedge clk);
            @(negedge clk); vsync_in = 1'b0;
            repeat (75) @(posedge clk);

            avs_rd(5'h13, cnt_val);
            avs_rd(5'h14, gr_val);
            avs_rd(5'h15, gg_val);
            avs_rd(5'h16, gb_val);
            $fwrite(gain_fd, "%0d %0d %0d %0d %0d\n",
                    f, cnt_val, $signed(gr_val), $signed(gg_val), $signed(gb_val));
        end

        repeat (8) @(posedge clk);
        $fclose(in_fd);
        $fclose(out_fd);
        $fclose(gain_fd);

        if (out_count == width * height * num_frames)
            $display("SIM_OK: Processed %0d pixels (%0dx%0d x %0d frames) through isp_awb_pipeline_12b.",
                     out_count, width, height, num_frames);
        else
            $display("SIM_ERROR: Expected %0d pixels, captured %0d.",
                     width * height * num_frames, out_count);

        $finish;
    end

endmodule
