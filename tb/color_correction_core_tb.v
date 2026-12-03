`timescale 1ns / 1ps

module color_correction_core_tb;

    reg         clk;
    reg         rst_n;
    reg         bypass;

    reg         valid_in;
    reg         hsync_in;
    reg         vsync_in;
    reg  [7:0]  r_in, g_in, b_in;

    reg  signed [15:0] c00, c01, c02;
    reg  signed [15:0] c10, c11, c12;
    reg  signed [15:0] c20, c21, c22;

    reg  signed [9:0]  offset_r, offset_g, offset_b;

    wire        valid_out;
    wire        hsync_out;
    wire        vsync_out;
    wire [7:0]  r_out, g_out, b_out;

    integer err_count;

    // Instantiate DUT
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
        .c00(c00), .c01(c01), .c02(c02),
        .c10(c10), .c11(c11), .c12(c12),
        .c20(c20), .c21(c21), .c22(c22),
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

    // 100 MHz clock (period = 10ns)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Helper task: set matrix to identity (1.0 = 4096 in Q4.12)
    task set_identity_matrix;
        begin
            c00 = 16'sd4096; c01 = 16'sd0;    c02 = 16'sd0;
            c10 = 16'sd0;    c11 = 16'sd4096; c12 = 16'sd0;
            c20 = 16'sd0;    c21 = 16'sd0;    c22 = 16'sd4096;
            offset_r = 10'sd0;
            offset_g = 10'sd0;
            offset_b = 10'sd0;
        end
    endtask

    // Helper task: send one pixel and check output after 3-cycle pipeline latency
    task send_and_check;
        input [7:0]  tr, tg, tb;
        input [7:0]  exp_r, exp_g, exp_b;
        input [127:0] test_name;
        begin
            @(negedge clk);
            valid_in = 1'b1;
            hsync_in = 1'b1;
            vsync_in = 1'b0;
            r_in     = tr;
            g_in     = tg;
            b_in     = tb;

            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;

            // Wait 2 more cycles (total 3 clock edges from input)
            repeat (2) @(posedge clk);
            #1;

            if (valid_out !== 1'b1 || r_out !== exp_r || g_out !== exp_g || b_out !== exp_b) begin
                $display("[FAIL] %0s | In=(%0d,%0d,%0d) Out=(%0d,%0d,%0d) Exp=(%0d,%0d,%0d) valid=%b",
                         test_name, tr, tg, tb, r_out, g_out, b_out, exp_r, exp_g, exp_b, valid_out);
                err_count = err_count + 1;
            end else begin
                $display("[PASS] %0s | In=(%0d,%0d,%0d) -> Out=(%0d,%0d,%0d)",
                         test_name, tr, tg, tb, r_out, g_out, b_out);
            end
        end
    endtask

    initial begin
        $dumpfile("sim/color_correction_core.vcd");
        $dumpvars(0, color_correction_core_tb);

        err_count = 0;
        rst_n     = 1'b0;
        bypass    = 1'b0;
        valid_in  = 1'b0;
        hsync_in  = 1'b0;
        vsync_in  = 1'b0;
        r_in      = 8'd0;
        g_in      = 8'd0;
        b_in      = 8'd0;
        set_identity_matrix();

        // Release reset
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // ---------------------------------------------------------------------
        // Test 1: Identity Matrix (Output == Input)
        // ---------------------------------------------------------------------
        send_and_check(8'd100, 8'd150, 8'd200, 8'd100, 8'd150, 8'd200, "Identity");

        // ---------------------------------------------------------------------
        // Test 2: White Balance / Gain + Brightness Offset
        //   R' = 1.5*R + 10  (1.5 = 6144)  -> 1.5*100 + 10 = 160
        //   G' = 1.0*G - 20  (1.0 = 4096)  -> 1.0*100 - 20 = 80
        //   B' = 0.5*B + 5   (0.5 = 2048)  -> 0.5*100 + 5  = 55
        // ---------------------------------------------------------------------
        c00 = 16'sd6144; c01 = 16'sd0;    c02 = 16'sd0;
        c10 = 16'sd0;    c11 = 16'sd4096; c12 = 16'sd0;
        c20 = 16'sd0;    c21 = 16'sd0;    c22 = 16'sd2048;
        offset_r =  10'sd10;
        offset_g = -10'sd20;
        offset_b =  10'sd5;
        send_and_check(8'd100, 8'd100, 8'd100, 8'd160, 8'd80, 8'd55, "Gain+Offset");

        // ---------------------------------------------------------------------
        // Test 3: Bypass Mode (ignores matrix and offsets)
        // ---------------------------------------------------------------------
        bypass = 1'b1;
        send_and_check(8'd45, 8'd123, 8'd210, 8'd45, 8'd123, 8'd210, "Bypass");
        bypass = 1'b0;

        // ---------------------------------------------------------------------
        // Test 4: Full 3x3 Color Correction Matrix (with negative off-diagonals)
        //   Row 0: [ 1.25, -0.25,  0.00 ] -> 1.25*120 - 0.25*80 = 150 - 20 = 130
        //   Row 1: [-0.25,  1.50, -0.25 ] -> -0.25*120 + 1.5*80 - 0.25*40 = -30 + 120 - 10 = 80
        //   Row 2: [ 0.00, -0.25,  1.25 ] -> -0.25*80 + 1.25*40 = -20 + 50 = 30
        // ---------------------------------------------------------------------
        c00 =  16'sd5120; c01 = -16'sd1024; c02 =  16'sd0;
        c10 = -16'sd1024; c11 =  16'sd6144; c12 = -16'sd1024;
        c20 =  16'sd0;    c21 = -16'sd1024; c22 =  16'sd5120;
        offset_r = 10'sd0;
        offset_g = 10'sd0;
        offset_b = 10'sd0;
        send_and_check(8'd120, 8'd80, 8'd40, 8'd130, 8'd80, 8'd30, "Full_3x3_CCM");

        // ---------------------------------------------------------------------
        // Test 5: Overflow (>255) & Underflow (<0) Clamping
        //   R' = 1.25*250 - 0.25*0   = 312.5 -> clamp to 255
        //   G' = -0.25*250 + 1.5*0 - 0.25*200 = -112.5 -> clamp to 0
        //   B' = -0.25*0 + 1.25*200  = 250   -> 250
        // ---------------------------------------------------------------------
        send_and_check(8'd250, 8'd0, 8'd200, 8'd255, 8'd0, 8'd250, "Clamp_Sat");

        // ---------------------------------------------------------------------
        // Test 6: Continuous Streaming (1 pixel/clock back-to-back)
        // ---------------------------------------------------------------------
        set_identity_matrix();
        offset_r = 10'sd10;
        offset_g = 10'sd10;
        offset_b = 10'sd10;

        @(negedge clk);
        valid_in = 1'b1; hsync_in = 1'b1;
        r_in = 8'd10; g_in = 8'd20; b_in = 8'd30;

        @(negedge clk);
        r_in = 8'd40; g_in = 8'd50; b_in = 8'd60;

        @(negedge clk);
        r_in = 8'd70; g_in = 8'd80; b_in = 8'd90;

        @(negedge clk);
        valid_in = 1'b0; hsync_in = 1'b0;
        // At this point, pixel 1 is at output
        #1;
        if (r_out !== 8'd20 || g_out !== 8'd30 || b_out !== 8'd40) begin
            $display("[FAIL] Stream_P1 | Out=(%0d,%0d,%0d) Exp=(20,30,40)", r_out, g_out, b_out);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] Stream_P1 | Out=(%0d,%0d,%0d)", r_out, g_out, b_out);
        end

        @(posedge clk); #1;
        if (r_out !== 8'd50 || g_out !== 8'd60 || b_out !== 8'd70) begin
            $display("[FAIL] Stream_P2 | Out=(%0d,%0d,%0d) Exp=(50,60,70)", r_out, g_out, b_out);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] Stream_P2 | Out=(%0d,%0d,%0d)", r_out, g_out, b_out);
        end

        @(posedge clk); #1;
        if (r_out !== 8'd80 || g_out !== 8'd90 || b_out !== 8'd100) begin
            $display("[FAIL] Stream_P3 | Out=(%0d,%0d,%0d) Exp=(80,90,100)", r_out, g_out, b_out);
            err_count = err_count + 1;
        end else begin
            $display("[PASS] Stream_P3 | Out=(%0d,%0d,%0d)", r_out, g_out, b_out);
        end

        repeat (3) @(posedge clk);

        if (err_count == 0)
            $display("=== ALL COLOR CORRECTION IP CORE TESTS PASSED ===");
        else
            $display("=== FAILED WITH %0d ERRORS ===", err_count);

        $finish;
    end

endmodule
