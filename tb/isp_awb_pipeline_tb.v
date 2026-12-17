`timescale 1ns / 1ps

module isp_awb_pipeline_tb;

    reg         clk;
    reg         rst_n;

    reg  [4:0]  avs_address;
    reg         avs_write;
    reg         avs_read;
    reg  [31:0] avs_writedata;
    wire [31:0] avs_readdata;

    reg         valid_in;
    reg         hsync_in;
    reg         vsync_in;
    reg  [7:0]  r_in, g_in, b_in;

    wire        valid_out;
    wire        hsync_out;
    wire        vsync_out;
    wire [7:0]  r_out, g_out, b_out;

    integer err_count;
    integer i;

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

    initial clk = 1'b0;
    always #5 clk = ~clk;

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

    task avs_rd_check;
        input [4:0]   addr;
        input [31:0]  expected;
        input [191:0] name;
        begin
            @(negedge clk);
            avs_address = addr;
            avs_read    = 1'b1;
            avs_write   = 1'b0;
            @(posedge clk);
            #1;
            avs_read    = 1'b0;
            if (avs_readdata !== expected) begin
                $display("[FAIL] Read %0s (addr 0x%h): got 0x%08h (%0d), expected 0x%08h (%0d)",
                         name, addr, avs_readdata, avs_readdata, expected, expected);
                err_count = err_count + 1;
            end
        end
    endtask

    task send_pixel;
        input        v, h, vs;
        input [7:0]  r, g, b;
        begin
            @(negedge clk);
            valid_in = v;
            hsync_in = h;
            vsync_in = vs;
            r_in     = r;
            g_in     = g;
            b_in     = b;
            @(posedge clk);
        end
    endtask

    task trigger_vsync_and_wait;
        begin
            send_pixel(1'b0, 1'b0, 1'b1, 8'd0, 8'd0, 8'd0);
            send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
            repeat (60) @(posedge clk);
        end
    endtask

    task check_out;
        input         exp_v;
        input [7:0]   exp_r, exp_g, exp_b;
        input [191:0] label;
        begin
            #1;
            if (valid_out !== exp_v || r_out !== exp_r || g_out !== exp_g || b_out !== exp_b) begin
                $display("[FAIL] %0s: got (v=%b RGB=%0d,%0d,%0d), exp (v=%b RGB=%0d,%0d,%0d)",
                         label, valid_out, r_out, g_out, b_out, exp_v, exp_r, exp_g, exp_b);
                err_count = err_count + 1;
            end
        end
    endtask

    initial begin
        err_count     = 0;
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

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // ---------------------------------------------------------------------
        // Test 1: Reset state & IP_ID
        // ---------------------------------------------------------------------
        avs_rd_check(5'h0D, 32'hCC03_0001, "IP_ID");
        avs_rd_check(5'h00, 32'h0000_0000, "CTRL_DEFAULT");
        $display("[INFO] Test 1 (Reset & IP_ID) completed.");

        // ---------------------------------------------------------------------
        // Test 2: Gray World stats & exact divider on (200, 150, 100) x 16
        //         en_awb=1 (bit5), force_update=1 (bit2) -> 0x24
        // ---------------------------------------------------------------------
        avs_wr(5'h00, 32'h0000_0024);
        for (i = 0; i < 16; i = i + 1) begin
            send_pixel(1'b1, 1'b1, 1'b0, 8'd200, 8'd150, 8'd100);
        end
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        trigger_vsync_and_wait();

        avs_rd_check(5'h10, 32'd3200, "AWB_SUM_R");
        avs_rd_check(5'h11, 32'd2400, "AWB_SUM_G");
        avs_rd_check(5'h12, 32'd1600, "AWB_SUM_B");
        avs_rd_check(5'h13, 32'd16,   "AWB_PIX_CNT");
        avs_rd_check(5'h14, 32'd3072, "AWB_GAIN_R_0.75");
        avs_rd_check(5'h15, 32'd4096, "AWB_GAIN_G_1.00");
        avs_rd_check(5'h16, 32'd6144, "AWB_GAIN_B_1.50");
        $display("[INFO] Test 2 (Gray World Stats & Divider) completed.");

        // ---------------------------------------------------------------------
        // Test 3: Frame 1 with (200, 150, 100) -> neutral gray (150, 150, 150)
        // ---------------------------------------------------------------------
        send_pixel(1'b1, 1'b1, 1'b0, 8'd200, 8'd150, 8'd100);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        check_out(1'b1, 8'd150, 8'd150, 8'd150, "AWB_Frame1_Neutral");
        $display("[INFO] Test 3 (Closed-Loop Neutral Correction) completed.");

        // ---------------------------------------------------------------------
        // Test 4: Gain clamping [0.5, 2.0] on extreme red frame (240, 20, 20)
        // ---------------------------------------------------------------------
        for (i = 0; i < 16; i = i + 1) begin
            send_pixel(1'b1, 1'b1, 1'b0, 8'd240, 8'd20, 8'd20);
        end
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        trigger_vsync_and_wait();

        avs_rd_check(5'h14, 32'd2048, "AWB_CLAMP_MIN_0.5");
        avs_rd_check(5'h15, 32'd8192, "AWB_CLAMP_MAX_G_2.0");
        avs_rd_check(5'h16, 32'd8192, "AWB_CLAMP_MAX_B_2.0");
        $display("[INFO] Test 4 (Gain Clamping [0.5, 2.0]) completed.");

        // ---------------------------------------------------------------------
        // Test 5a: Linear-Light AWB (en_awb=1, en_degamma=1, en_gamma=1 -> 0x3C)
        //          Input (192, 128, 64) -> Degamma (134, 55, 13)
        //          total=3232 -> gain_r=2058, gain_g=5014, gain_b=8192
        // ---------------------------------------------------------------------
        avs_wr(5'h00, 32'h0000_003C);
        for (i = 0; i < 16; i = i + 1) begin
            send_pixel(1'b1, 1'b1, 1'b0, 8'd192, 8'd128, 8'd64);
        end
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        trigger_vsync_and_wait();

        avs_rd_check(5'h10, 32'd2144, "LIN_AWB_SUM_R");
        avs_rd_check(5'h11, 32'd880,  "LIN_AWB_SUM_G");
        avs_rd_check(5'h12, 32'd208,  "LIN_AWB_SUM_B");
        avs_rd_check(5'h14, 32'd2058, "LIN_AWB_GAIN_R");
        avs_rd_check(5'h15, 32'd5014, "LIN_AWB_GAIN_G");
        avs_rd_check(5'h16, 32'd8192, "LIN_AWB_GAIN_B");

        // ---------------------------------------------------------------------
        // Test 5b: Manual CCM fallback (en_awb=0, en_degamma=0, en_gamma=0)
        //          Set gain=0.5 (2048) + offset=+10 -> (100,100,100) -> (60,60,60)
        // ---------------------------------------------------------------------
        avs_wr(5'h01, 32'sd2048); avs_wr(5'h02, 32'sd0);    avs_wr(5'h03, 32'sd0);
        avs_wr(5'h04, 32'sd0);    avs_wr(5'h05, 32'sd2048); avs_wr(5'h06, 32'sd0);
        avs_wr(5'h07, 32'sd0);    avs_wr(5'h08, 32'sd0);    avs_wr(5'h09, 32'sd2048);
        avs_wr(5'h0A, 32'sd10);   avs_wr(5'h0B, 32'sd10);   avs_wr(5'h0C, 32'sd10);
        avs_wr(5'h00, 32'h0000_0004); // en_awb=0, force_update=1

        send_pixel(1'b1, 1'b1, 1'b0, 8'd100, 8'd100, 8'd100);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        check_out(1'b1, 8'd60, 8'd60, 8'd60, "Manual_CCM_Fallback");
        $display("[INFO] Test 5 (Linear-Light AWB & Manual CCM Fallback) completed.");

        if (err_count == 0) begin
            $display("=========================================================");
            $display("PASS: isp_awb_pipeline_tb completed with 0 errors!");
            $display("=========================================================");
        end else begin
            $display("=========================================================");
            $display("FAIL: isp_awb_pipeline_tb had %0d errors!", err_count);
            $display("=========================================================");
        end
        $finish;
    end

endmodule
