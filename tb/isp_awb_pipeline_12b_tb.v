`timescale 1ns / 1ps

module isp_awb_pipeline_12b_tb;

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

    integer err_cnt;
    integer k;
    reg [31:0] rd_val;
    reg [31:0] cnt_val, gr_val, gg_val, gb_val;
    reg [7:0]  cap_r [0:15];
    reg [7:0]  cap_g [0:15];
    reg [7:0]  cap_b [0:15];
    integer    cap_idx;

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

    task send_pixel;
        input [7:0] r, g, b;
        begin
            @(negedge clk);
            valid_in = 1'b1;
            hsync_in = 1'b1;
            vsync_in = 1'b0;
            r_in     = r;
            g_in     = g;
            b_in     = b;
        end
    endtask

    task idle_cycles;
        input integer n;
        integer idx;
        begin
            for (idx = 0; idx < n; idx = idx + 1) begin
                @(negedge clk);
                valid_in = 1'b0;
                hsync_in = 1'b0;
                vsync_in = 1'b0;
                r_in     = 8'd0;
                g_in     = 8'd0;
                b_in     = 8'd0;
            end
        end
    endtask

    task pulse_vsync_and_wait;
        begin
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            vsync_in = 1'b1;
            @(posedge clk);
            @(negedge clk);
            vsync_in = 1'b0;
            repeat (75) @(posedge clk);
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && valid_out && cap_idx < 16) begin
            cap_r[cap_idx] = r_out;
            cap_g[cap_idx] = g_out;
            cap_b[cap_idx] = b_out;
            cap_idx        = cap_idx + 1;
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
        err_cnt       = 0;
        cap_idx       = 0;

        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Test 1: Reset & IP_ID
        avs_rd(5'h0D, rd_val);
        if (rd_val !== 32'hCC04_0001) begin
            $display("FAIL Test 1: IP_ID expected 0xCC040001, got 0x%08x", rd_val);
            err_cnt = err_cnt + 1;
        end else begin
            $display("PASS Test 1: IP_ID = 0x%08x", rd_val);
        end

        // Test 2: 12-bit Degamma/Gamma shadow detail preservation (sRGB 1..10)
        // CTRL: force_update=1 (bit2), en_degamma=1 (bit3), en_gamma=1 (bit4) -> 0x1C
        avs_wr(5'h00, 32'h0000_001C);
        cap_idx = 0;
        for (k = 1; k <= 10; k = k + 1) begin
            send_pixel(k[7:0], k[7:0], k[7:0]);
        end
        idle_cycles(10);

        if (cap_idx != 10) begin
            $display("FAIL Test 2: expected 10 output pixels, got %0d", cap_idx);
            err_cnt = err_cnt + 1;
        end else begin
            for (k = 0; k < 10; k = k + 1) begin
                if (cap_r[k] !== (k + 1) || cap_g[k] !== (k + 1) || cap_b[k] !== (k + 1)) begin
                    $display("FAIL Test 2: sRGB %0d round-trip got (%0d,%0d,%0d)",
                             k + 1, cap_r[k], cap_g[k], cap_b[k]);
                    err_cnt = err_cnt + 1;
                end
            end
            if (err_cnt == 0)
                $display("PASS Test 2: 12-bit Degamma/Gamma shadow sRGB 1..10 round-trip exact (0 error)");
        end

        // Test 3: Robust AWB Pixel Filtering (en_degamma=0, en_gamma=0, en_awb=1, en_awb_filter=1, iir=0)
        // Flush Test 2 frame statistics first via vsync pulse
        pulse_vsync_and_wait();
        // CTRL: force_update=1 (bit2), en_awb=1 (bit5), en_awb_filter=1 (bit6) -> 0x64
        avs_wr(5'h00, 32'h0000_0064);
        // 4 valid cast pixels (120, 90, 60) + 6 outliers (2x white, 2x dark, 2x pure green)
        for (k = 0; k < 4; k = k + 1) send_pixel(8'd120, 8'd90, 8'd60);
        for (k = 0; k < 2; k = k + 1) send_pixel(8'd255, 8'd255, 8'd255);
        for (k = 0; k < 2; k = k + 1) send_pixel(8'd2, 8'd2, 8'd2);
        for (k = 0; k < 2; k = k + 1) send_pixel(8'd0, 8'd255, 8'd0);
        idle_cycles(5);
        pulse_vsync_and_wait();

        avs_rd(5'h13, cnt_val);
        avs_rd(5'h14, gr_val);
        avs_rd(5'h15, gg_val);
        avs_rd(5'h16, gb_val);
        if (cnt_val !== 32'd4 || $signed(gr_val) !== 3071 || $signed(gg_val) !== 4096 || $signed(gb_val) !== 6146) begin
            $display("FAIL Test 3: cnt=%0d (exp 4), gains=(%0d,%0d,%0d) exp (3071,4096,6146)",
                     cnt_val, $signed(gr_val), $signed(gg_val), $signed(gb_val));
            err_cnt = err_cnt + 1;
        end else begin
            $display("PASS Test 3: Robust filter accepted 4/10 pixels, gains=(%0d,%0d,%0d)",
                     $signed(gr_val), $signed(gg_val), $signed(gb_val));
        end

        // Test 4: Temporal IIR Smoothing (iir_shift=2, alpha=1/4) -> CTRL = 0x164
        avs_wr(5'h00, 32'h0000_0164);

        // Frame 1 of neutral (90,90,90) -> raw=(4096,4096,4096) -> exp (3327, 4096, 5634)
        for (k = 0; k < 4; k = k + 1) send_pixel(8'd90, 8'd90, 8'd90);
        idle_cycles(5);
        pulse_vsync_and_wait();
        avs_rd(5'h14, gr_val);
        avs_rd(5'h16, gb_val);
        if ($signed(gr_val) !== 3327 || $signed(gb_val) !== 5634) begin
            $display("FAIL Test 4a: IIR frame 1 got (%0d,%0d), exp (3327,5634)", $signed(gr_val), $signed(gb_val));
            err_cnt = err_cnt + 1;
        end

        // Frame 2 -> exp (3519, 4096, 5250)
        for (k = 0; k < 4; k = k + 1) send_pixel(8'd90, 8'd90, 8'd90);
        idle_cycles(5);
        pulse_vsync_and_wait();
        avs_rd(5'h14, gr_val);
        avs_rd(5'h16, gb_val);
        if ($signed(gr_val) !== 3519 || $signed(gb_val) !== 5250) begin
            $display("FAIL Test 4b: IIR frame 2 got (%0d,%0d), exp (3519,5250)", $signed(gr_val), $signed(gb_val));
            err_cnt = err_cnt + 1;
        end

        // Frame 3 -> exp (3663, 4096, 4962)
        for (k = 0; k < 4; k = k + 1) send_pixel(8'd90, 8'd90, 8'd90);
        idle_cycles(5);
        pulse_vsync_and_wait();
        avs_rd(5'h14, gr_val);
        avs_rd(5'h16, gb_val);
        if ($signed(gr_val) !== 3663 || $signed(gb_val) !== 4962) begin
            $display("FAIL Test 4c: IIR frame 3 got (%0d,%0d), exp (3663,4962)", $signed(gr_val), $signed(gb_val));
            err_cnt = err_cnt + 1;
        end else begin
            $display("PASS Test 4: Temporal IIR (alpha=1/4) 3-frame convergence exact");
        end

        // Test 5: Manual CCM fallback (en_awb=0, en_degamma=0, en_gamma=0, c00=2048, off_r=10)
        avs_wr(5'h01, 32'd2048);
        avs_wr(5'h0A, 32'd10);
        avs_wr(5'h00, 32'h0000_0004); // force_update=1, all enables=0
        cap_idx = 0;
        send_pixel(8'd100, 8'd50, 8'd25);
        idle_cycles(8);
        if (cap_idx != 1 || cap_r[0] !== 8'd60 || cap_g[0] !== 8'd50 || cap_b[0] !== 8'd25) begin
            $display("FAIL Test 5: Manual CCM fallback got (%0d,%0d,%0d), exp (60,50,25)",
                     cap_r[0], cap_g[0], cap_b[0]);
            err_cnt = err_cnt + 1;
        end else begin
            $display("PASS Test 5: Manual CCM fallback exact (60,50,25)");
        end

        if (err_cnt == 0)
            $display("ALL TESTS PASSED (0 errors).");
        else
            $display("FAILED with %0d error(s).", err_cnt);

        $finish;
    end

endmodule
