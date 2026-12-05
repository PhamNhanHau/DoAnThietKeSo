`timescale 1ns / 1ps

module color_correction_avalon_tb;

    reg         clk;
    reg         rst_n;
    reg  [3:0]  avs_address;
    reg         avs_write;
    reg         avs_read;
    reg  [31:0] avs_writedata;
    wire [31:0] avs_readdata;

    reg         valid_in, hsync_in, vsync_in;
    reg  [7:0]  r_in, g_in, b_in;

    wire        valid_out, hsync_out, vsync_out;
    wire [7:0]  r_out, g_out, b_out;

    integer errors;
    reg [31:0] rd_val;

    color_correction_avalon dut (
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
            @(negedge clk);
            avs_write     = 1'b0;
        end
    endtask

    task avs_rd;
        input  [3:0]  addr;
        output [31:0] data;
        begin
            @(negedge clk);
            avs_address = addr;
            avs_read    = 1'b1;
            avs_write   = 1'b0;
            @(posedge clk);
            #1;
            data = avs_readdata;
            @(negedge clk);
            avs_read = 1'b0;
        end
    endtask

    task send_and_check_pixel;
        input [7:0] ri, gi, bi;
        input [7:0] er, eg, eb;
        input [8*24-1:0] label;
        begin
            @(negedge clk);
            valid_in = 1'b1;
            hsync_in = 1'b1;
            vsync_in = 1'b0;
            r_in = ri; g_in = gi; b_in = bi;
            @(posedge clk); // Stage 1 latches pixel
            @(negedge clk);
            valid_in = 1'b0;
            hsync_in = 1'b0;
            @(posedge clk); // Stage 2
            @(posedge clk); // Stage 3 -> output valid
            #1;
            if (!valid_out || r_out !== er || g_out !== eg || b_out !== eb) begin
                $display("FAIL [%0s]: got (%0d,%0d,%0d) valid=%b, expected (%0d,%0d,%0d)",
                         label, r_out, g_out, b_out, valid_out, er, eg, eb);
                errors = errors + 1;
            end else begin
                $display("PASS [%0s]: RGB_out=(%0d,%0d,%0d)", label, r_out, g_out, b_out);
            end
        end
    endtask

    initial begin
        $dumpfile("sim/color_correction_avalon.vcd");
        $dumpvars(0, color_correction_avalon_tb);

        clk = 0; rst_n = 0;
        avs_address = 0; avs_write = 0; avs_read = 0; avs_writedata = 0;
        valid_in = 0; hsync_in = 0; vsync_in = 0;
        r_in = 0; g_in = 0; b_in = 0;
        errors = 0;

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // 1. Check IP_ID register (0xD) and default Identity Matrix
        avs_rd(4'hD, rd_val);
        if (rd_val !== 32'hCC01_0001) begin
            $display("FAIL [IP_ID]: got %h", rd_val);
            errors = errors + 1;
        end else begin
            $display("PASS [IP_ID]: 0x%h", rd_val);
        end

        send_and_check_pixel(8'd100, 8'd150, 8'd200, 8'd100, 8'd150, 8'd200, "Reset_Identity");

        // 2. Write new Gain+Offset matrix into Shadow Registers (R*1.5 + 10, G*0.5, B*1.0 - 20)
        avs_wr(4'h1, 32'sd6144); // c00 = 1.5
        avs_wr(4'h5, 32'sd2048); // c11 = 0.5
        avs_wr(4'h9, 32'sd4096); // c22 = 1.0
        avs_wr(4'hA, 32'sd10);   // off_r = +10
        avs_wr(4'hB, 32'sd0);    // off_g = 0
        avs_wr(4'hC, -32'sd20);  // off_b = -20

        // Verify signed readback of negative offset
        avs_rd(4'hC, rd_val);
        if ($signed(rd_val) !== -32'sd20) begin
            $display("FAIL [Readback_OFF_B]: got %0d", $signed(rd_val));
            errors = errors + 1;
        end else begin
            $display("PASS [Readback_OFF_B]: %0d", $signed(rd_val));
        end

        // Arm commit (bit[1]=1), do NOT pulse vsync yet
        avs_wr(4'h0, 32'h0000_0002);
        avs_rd(4'h0, rd_val);
        if (rd_val[1] !== 1'b1) begin
            $display("FAIL [CommitPending_Set]: CTRL=%h", rd_val);
            errors = errors + 1;
        end else begin
            $display("PASS [CommitPending_Set]: CTRL=0x%h", rd_val);
        end

        // 3. Anti-tearing check: pixel BEFORE vsync must STILL use OLD Identity matrix!
        send_and_check_pixel(8'd100, 8'd150, 8'd200, 8'd100, 8'd150, 8'd200, "PreVsync_NoTearing");

        // 4. Pulse vsync_in rising edge -> Shadow registers latch atomically into Active!
        @(negedge clk);
        vsync_in = 1'b1;
        @(posedge clk);
        @(negedge clk);
        vsync_in = 1'b0;
        @(posedge clk);

        // Verify commit_pending auto-cleared
        avs_rd(4'h0, rd_val);
        if (rd_val[1] !== 1'b0) begin
            $display("FAIL [CommitPending_Cleared]: CTRL=%h", rd_val);
            errors = errors + 1;
        end else begin
            $display("PASS [CommitPending_Cleared]: CTRL=0x%h", rd_val);
        end

        // Pixel AFTER vsync must now use NEW matrix:
        // R = 100*1.5 + 10 = 160, G = 150*0.5 = 75, B = 200*1.0 - 20 = 180
        send_and_check_pixel(8'd100, 8'd150, 8'd200, 8'd160, 8'd75, 8'd180, "PostVsync_NewMatrix");

        // 5. Test Bypass + force_update (bit[2]=1, bit[0]=1 -> 0x5)
        avs_wr(4'h0, 32'h0000_0005);
        send_and_check_pixel(8'd100, 8'd150, 8'd200, 8'd100, 8'd150, 8'd200, "ForceUpdate_Bypass");

        if (errors == 0)
            $display("=== ALL AVALON-MM + SHADOW REGISTER TESTS PASSED ===");
        else
            $display("=== TESTS FAILED: %0d errors ===", errors);

        $finish;
    end

endmodule
