`timescale 1ns / 1ps

// =============================================================================
// Testbench: tb_video_sim
// Description:
//   Streams a real video (sim/input_video.bin, raw RGB888 frames) through
//   color_correction_avalon at 1 pixel/clock. Color presets are changed
//   through the Avalon-MM bus in the MIDDLE of a frame (shadow registers +
//   commit) and must only take effect at the next vsync (anti-tearing).
//
// sim/video_cfg.txt format (decimal):
//   width height num_frames num_events
//   frame_idx bypass c00 c01 c02 c10 c11 c12 c20 c21 c22 off_r off_g off_b   (x num_events)
// =============================================================================
module tb_video_sim;

    localparam MAX_EV = 32;

    reg clk;
    reg rst_n;

    reg [3:0]  avs_address;
    reg        avs_write;
    reg        avs_read;
    reg [31:0] avs_writedata;
    wire [31:0] avs_readdata;

    reg        valid_in, hsync_in, vsync_in;
    reg  [7:0] r_in, g_in, b_in;

    wire       valid_out, hsync_out, vsync_out;
    wire [7:0] r_out, g_out, b_out;

    color_correction_avalon dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .avs_address  (avs_address),
        .avs_write    (avs_write),
        .avs_read     (avs_read),
        .avs_writedata(avs_writedata),
        .avs_readdata (avs_readdata),
        .valid_in     (valid_in),
        .hsync_in     (hsync_in),
        .vsync_in     (vsync_in),
        .r_in         (r_in),
        .g_in         (g_in),
        .b_in         (b_in),
        .valid_out    (valid_out),
        .hsync_out    (hsync_out),
        .vsync_out    (vsync_out),
        .r_out        (r_out),
        .g_out        (g_out),
        .b_out        (b_out)
    );

    always #5 clk = ~clk;

    integer cfg_fd, in_fd, out_fd, scan_ret;
    integer width, height, num_frames, num_events;
    integer f, x, y, next_ev, out_count, ch;

    integer ev_frame  [0:MAX_EV-1];
    integer ev_bypass [0:MAX_EV-1];
    integer ev_c      [0:MAX_EV*9-1];
    integer ev_off    [0:MAX_EV*3-1];

    integer i;

    // Capture every valid output pixel as hex text (%c cannot emit a 0x00 byte in Icarus)
    always @(posedge clk) begin
        if (rst_n && valid_out) begin
            $fwrite(out_fd, "%02x%02x%02x\n", r_out, g_out, b_out);
            out_count = out_count + 1;
        end
    end

    // One-cycle Avalon-MM write
    task avs_write_reg;
        input [3:0]  addr;
        input [31:0] data;
        begin
            @(negedge clk);
            avs_address   = addr;
            avs_writedata = data;
            avs_write     = 1'b1;
            @(negedge clk);
            avs_write     = 1'b0;
        end
    endtask

    // Program one preset into shadow registers, then commit (or force update)
    task program_event;
        input integer ev_idx;
        input         force_upd;
        reg [31:0] ctrl;
        begin
            for (i = 0; i < 9; i = i + 1)
                avs_write_reg(i + 1, ev_c[ev_idx*9 + i] & 32'h0000FFFF);
            for (i = 0; i < 3; i = i + 1)
                avs_write_reg(4'hA + i, ev_off[ev_idx*3 + i] & 32'h000003FF);
            ctrl = 32'd0;
            ctrl[0] = ev_bypass[ev_idx][0];
            ctrl[1] = ~force_upd;
            ctrl[2] = force_upd;
            avs_write_reg(4'h0, ctrl);
        end
    endtask

    // One clock of blanking / idle
    task idle_clk;
        input vs;
        begin
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            vsync_in = vs;
            r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        avs_address = 4'd0; avs_write = 1'b0; avs_read = 1'b0; avs_writedata = 32'd0;
        valid_in = 1'b0; hsync_in = 1'b0; vsync_in = 1'b0;
        r_in = 8'd0; g_in = 8'd0; b_in = 8'd0;
        out_count = 0;
        next_ev = 0;

        cfg_fd = $fopen("sim/video_cfg.txt", "r");
        if (cfg_fd == 0) begin
            $display("ERROR: Cannot open sim/video_cfg.txt");
            $finish;
        end
        scan_ret = $fscanf(cfg_fd, "%d %d %d %d\n", width, height, num_frames, num_events);
        if (num_events > MAX_EV) begin
            $display("ERROR: num_events %0d exceeds MAX_EV %0d", num_events, MAX_EV);
            $finish;
        end
        for (i = 0; i < num_events; i = i + 1) begin
            scan_ret = $fscanf(cfg_fd, "%d %d %d %d %d %d %d %d %d %d %d %d %d %d\n",
                ev_frame[i], ev_bypass[i],
                ev_c[i*9+0], ev_c[i*9+1], ev_c[i*9+2],
                ev_c[i*9+3], ev_c[i*9+4], ev_c[i*9+5],
                ev_c[i*9+6], ev_c[i*9+7], ev_c[i*9+8],
                ev_off[i*3+0], ev_off[i*3+1], ev_off[i*3+2]);
        end
        $fclose(cfg_fd);

        in_fd  = $fopen("sim/input_video.bin", "rb");
        out_fd = $fopen("sim/output_video.hex", "w");
        if (in_fd == 0 || out_fd == 0) begin
            $display("ERROR: Cannot open video input/output files.");
            $finish;
        end

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        if (num_events > 0 && ev_frame[0] == 0) begin
            program_event(0, 1'b1);
            next_ev = 1;
        end

        for (f = 0; f < num_frames; f = f + 1) begin
            // Vertical blanking with vsync pulse (shadow -> active latch happens here)
            idle_clk(1'b1);
            idle_clk(1'b1);
            idle_clk(1'b0);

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
                idle_clk(1'b0);
                idle_clk(1'b0);

                // Mid-frame preset change for next frame (must not tear current frame)
                if (y == (height / 2) && next_ev < num_events && ev_frame[next_ev] == f + 1) begin
                    program_event(next_ev, 1'b0);
                    next_ev = next_ev + 1;
                end
            end
        end

        repeat (8) @(posedge clk);

        $fclose(in_fd);
        $fclose(out_fd);

        if (out_count == width * height * num_frames)
            $display("SIM_OK: Processed %0d pixels (%0dx%0d x %0d frames) through color_correction_avalon.",
                     out_count, width, height, num_frames);
        else
            $display("SIM_ERROR: Expected %0d pixels, captured %0d.",
                     width * height * num_frames, out_count);

        $finish;
    end

endmodule
