`timescale 1ns / 1ps

module isp_color_pipeline_tb;

    reg         clk;
    reg         rst_n;

    reg  [3:0]  avs_address;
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

    // 100 MHz clock
    initial clk = 1'b0;
    always #5 clk = ~clk;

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

    task avs_rd_check;
        input [3:0]  addr;
        input [31:0] expected;
        input [127:0] name;
        begin
            @(negedge clk);
            avs_address = addr;
            avs_read    = 1'b1;
            avs_write   = 1'b0;
            @(posedge clk);
            #1;
            avs_read    = 1'b0;
            if (avs_readdata !== expected) begin
                $display("[FAIL] Read %0s (addr 0x%h): got 0x%08h, expected 0x%08h",
                         name, addr, avs_readdata, expected);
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

    task check_out;
        input        exp_v, exp_h, exp_vs;
        input [7:0]  exp_r, exp_g, exp_b;
        input [191:0] label;
        begin
            #1;
            if (valid_out !== exp_v || hsync_out !== exp_h || vsync_out !== exp_vs ||
                r_out !== exp_r || g_out !== exp_g || b_out !== exp_b) begin
                $display("[FAIL] %0s: got (v=%b h=%b vs=%b RGB=%0d,%0d,%0d), exp (v=%b h=%b vs=%b RGB=%0d,%0d,%0d)",
                         label, valid_out, hsync_out, vsync_out, r_out, g_out, b_out,
                         exp_v, exp_h, exp_vs, exp_r, exp_g, exp_b);
                err_count = err_count + 1;
            end
        end
    endtask

    task set_identity_matrix;
        begin
            avs_wr(4'h1, 32'sd4096); avs_wr(4'h2, 32'sd0);    avs_wr(4'h3, 32'sd0);
            avs_wr(4'h4, 32'sd0);    avs_wr(4'h5, 32'sd4096); avs_wr(4'h6, 32'sd0);
            avs_wr(4'h7, 32'sd0);    avs_wr(4'h8, 32'sd0);    avs_wr(4'h9, 32'sd4096);
            avs_wr(4'hA, 32'sd0);    avs_wr(4'hB, 32'sd0);    avs_wr(4'hC, 32'sd0);
        end
    endtask

    initial begin
        err_count     = 0;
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

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // ---------------------------------------------------------------------
        // Test 1: Reset state & IP_ID readback
        // ---------------------------------------------------------------------
        avs_rd_check(4'hD, 32'hCC02_0001, "IP_ID");
        avs_rd_check(4'h0, 32'h0000_0000, "CTRL_DEFAULT");
        $display("[INFO] Test 1 (Reset & IP_ID) completed.");

        // ---------------------------------------------------------------------
        // Test 2: Pure CCM mode (en_degamma=0, en_gamma=0), 5-cycle latency
        //         Apply Gain = 1.5 (6144), Offset = +10
        // ---------------------------------------------------------------------
        avs_wr(4'h1, 32'sd6144); avs_wr(4'h5, 32'sd6144); avs_wr(4'h9, 32'sd6144);
        avs_wr(4'hA, 32'sd10);   avs_wr(4'hB, 32'sd10);   avs_wr(4'hC, 32'sd10);
        avs_wr(4'h0, 32'h0000_0004); // force_update=1, bypass=0, en_degamma=0, en_gamma=0

        // Send pixel (100, 150, 200) -> expected (160, 235, 255) after 5 cycles
        send_pixel(1'b1, 1'b1, 1'b0, 8'd100, 8'd150, 8'd200); // T=1
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // T=2
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // T=3
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // T=4
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // T=5 (valid_out goes high!)
        check_out(1'b1, 1'b1, 1'b0, 8'd160, 8'd235, 8'd255, "Pure_CCM_5cyc");
        $display("[INFO] Test 2 (Pure CCM 5-cycle latency) completed.");

        // ---------------------------------------------------------------------
        // Test 3a: Degamma-only (en_degamma=1, en_gamma=0, identity CCM)
        //          Spot checks at 0, 12, 64, 128, 192, 255
        // ---------------------------------------------------------------------
        set_identity_matrix();
        avs_wr(4'h0, 32'h0000_000C); // force_update=1 (bit2), en_degamma=1 (bit3)

        send_pixel(1'b1, 1'b0, 1'b0, 8'd0,   8'd12,  8'd64);  // P0
        send_pixel(1'b1, 1'b0, 1'b0, 8'd128, 8'd192, 8'd255); // P1
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // flush
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // flush
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // P0 out
        check_out(1'b1, 1'b0, 1'b0, 8'd0, 8'd1, 8'd13, "Degamma_0_12_64");
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);   // P1 out
        check_out(1'b1, 1'b0, 1'b0, 8'd55, 8'd134, 8'd255, "Degamma_128_192_255");

        // ---------------------------------------------------------------------
        // Test 3b: Gamma-only (en_degamma=0, en_gamma=1, identity CCM)
        // ---------------------------------------------------------------------
        avs_wr(4'h0, 32'h0000_0014); // force_update=1 (bit2), en_gamma=1 (bit4)

        send_pixel(1'b1, 1'b0, 1'b0, 8'd0,   8'd12,  8'd64);  // P0
        send_pixel(1'b1, 1'b0, 1'b0, 8'd128, 8'd192, 8'd255); // P1
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd0, 8'd61, 8'd137, "Gamma_0_12_64");
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,   8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd188, 8'd225, 8'd255, "Gamma_128_192_255");
        $display("[INFO] Test 3 (Degamma & Gamma spot checks) completed.");

        // ---------------------------------------------------------------------
        // Test 4: Full Linear-Light ISP (en_degamma=1, en_gamma=1)
        //         White Balance matrix: diag(0.90->3686, 1.00->4096, 1.25->5120)
        //         Input (128, 64, 192) -> Degamma(55, 13, 134)
        //         -> CCM(49, 13, 168) -> Gamma(121, 64, 212)
        // ---------------------------------------------------------------------
        avs_wr(4'h1, 32'sd3686);
        avs_wr(4'h5, 32'sd4096);
        avs_wr(4'h9, 32'sd5120);
        avs_wr(4'h0, 32'h0000_001C); // force_update=1, en_degamma=1, en_gamma=1
        avs_rd_check(4'h0, 32'h0000_0018, "CTRL_BOTH_LUT_ON");

        send_pixel(1'b1, 1'b0, 1'b0, 8'd128, 8'd64, 8'd192);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,  8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,  8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,  8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,   8'd0,  8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd121, 8'd64, 8'd212, "Full_Linear_ISP");
        $display("[INFO] Test 4 (Full Linear-Light ISP) completed.");

        // ---------------------------------------------------------------------
        // Test 5: Anti-tearing via Shadow Registers (commit=1, force_update=0)
        //         Arm Identity + Degamma=0 + Gamma=0 mid-frame;
        //         verify current frame still uses White Balance + LUTs until vsync.
        // ---------------------------------------------------------------------
        set_identity_matrix();
        avs_wr(4'h0, 32'h0000_0002); // commit=1, force_update=0, en_degamma=0, en_gamma=0
        avs_rd_check(4'h0, 32'h0000_001A, "CTRL_COMMIT_PENDING");

        // Mid-frame pixel (still uses old active White Balance + Linear ISP)
        send_pixel(1'b1, 1'b0, 1'b0, 8'd128, 8'd64, 8'd192);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd121, 8'd64, 8'd212, "AntiTear_PreVsync");

        // Trigger vsync rising edge
        send_pixel(1'b0, 1'b0, 1'b1, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        avs_rd_check(4'h0, 32'h0000_0000, "CTRL_POST_VSYNC");

        // New frame pixel (now Identity + LUTs OFF -> exact passthrough)
        send_pixel(1'b1, 1'b0, 1'b0, 8'd128, 8'd64, 8'd192);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, 8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd128, 8'd64, 8'd192, "AntiTear_PostVsync");
        $display("[INFO] Test 5 (Anti-tearing Shadow Registers) completed.");

        // ---------------------------------------------------------------------
        // Test 6: Bypass mode (bypass=1, en_degamma=0, en_gamma=0)
        // ---------------------------------------------------------------------
        avs_wr(4'h1, 32'sd0); avs_wr(4'h5, 32'sd0); avs_wr(4'h9, 32'sd0); // Zero matrix
        avs_wr(4'h0, 32'h0000_0005); // force_update=1 (bit2), bypass=1 (bit0)

        send_pixel(1'b1, 1'b0, 1'b0, 8'd42, 8'd123, 8'd231);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,  8'd0,   8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,  8'd0,   8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,  8'd0,   8'd0);
        send_pixel(1'b0, 1'b0, 1'b0, 8'd0,  8'd0,   8'd0);
        check_out(1'b1, 1'b0, 1'b0, 8'd42, 8'd123, 8'd231, "Bypass_Mode");
        $display("[INFO] Test 6 (Bypass mode) completed.");

        if (err_count == 0) begin
            $display("=========================================================");
            $display("PASS: isp_color_pipeline_tb completed with 0 errors!");
            $display("=========================================================");
        end else begin
            $display("=========================================================");
            $display("FAIL: isp_color_pipeline_tb had %0d errors!", err_count);
            $display("=========================================================");
        end
        $finish;
    end

endmodule
