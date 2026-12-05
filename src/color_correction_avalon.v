`timescale 1ns / 1ps

// =============================================================================
// Module: color_correction_avalon
// Description:
//   Avalon-MM Slave wrapper around color_correction_core with double-buffered
//   (shadow -> active) configuration registers synchronized to vsync_in to
//   prevent mid-frame color tearing.
//
// Register Map (Word-addressed avs_address[3:0], 32-bit data):
//   0x0 : CTRL   [0]=bypass, [1]=commit (arm vsync update), [2]=force_update
//                Readback: {29'd0, 1'b0, commit_pending, act_bypass}
//   0x1 : C00    signed [15:0] Q4.12 (default: +4096 = 1.0)
//   0x2 : C01    signed [15:0] Q4.12 (default: 0)
//   0x3 : C02    signed [15:0] Q4.12 (default: 0)
//   0x4 : C10    signed [15:0] Q4.12 (default: 0)
//   0x5 : C11    signed [15:0] Q4.12 (default: +4096 = 1.0)
//   0x6 : C12    signed [15:0] Q4.12 (default: 0)
//   0x7 : C20    signed [15:0] Q4.12 (default: 0)
//   0x8 : C21    signed [15:0] Q4.12 (default: 0)
//   0x9 : C22    signed [15:0] Q4.12 (default: +4096 = 1.0)
//   0xA : OFF_R  signed [9:0]        (default: 0)
//   0xB : OFF_G  signed [9:0]        (default: 0)
//   0xC : OFF_B  signed [9:0]        (default: 0)
//   0xD : IP_ID  Read-only 32'hCC01_0001
// =============================================================================
module color_correction_avalon (
    input  wire        clk,
    input  wire        rst_n,

    // Avalon-MM Slave Control Interface (synchronous to clk)
    input  wire [3:0]  avs_address,
    input  wire        avs_write,
    input  wire        avs_read,
    input  wire [31:0] avs_writedata,
    output reg  [31:0] avs_readdata,

    // Video Stream Input (RGB888)
    input  wire        valid_in,
    input  wire        hsync_in,
    input  wire        vsync_in,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,

    // Video Stream Output (RGB888, 3-cycle latency)
    output wire        valid_out,
    output wire        hsync_out,
    output wire        vsync_out,
    output wire [7:0]  r_out,
    output wire [7:0]  g_out,
    output wire [7:0]  b_out
);

    localparam [31:0] IP_ID_VAL = 32'hCC01_0001;
    localparam signed [15:0] Q4_12_ONE = 16'sd4096;

    // Shadow registers (written by CPU via Avalon-MM at any time)
    reg               sh_bypass;
    reg signed [15:0] sh_c00, sh_c01, sh_c02;
    reg signed [15:0] sh_c10, sh_c11, sh_c12;
    reg signed [15:0] sh_c20, sh_c21, sh_c22;
    reg signed [9:0]  sh_off_r, sh_off_g, sh_off_b;

    // Active registers (latched atomically on vsync rising edge or force_update)
    reg               act_bypass;
    reg signed [15:0] act_c00, act_c01, act_c02;
    reg signed [15:0] act_c10, act_c11, act_c12;
    reg signed [15:0] act_c20, act_c21, act_c22;
    reg signed [9:0]  act_off_r, act_off_g, act_off_b;

    reg commit_pending;
    reg vsync_d;

    wire vsync_rising = vsync_in & ~vsync_d;
    wire ctrl_write   = avs_write && (avs_address == 4'h0);
    wire force_update = ctrl_write && avs_writedata[2];
    wire do_update    = force_update || (commit_pending && vsync_rising);

    // Next shadow bypass value when force_update and bypass are written together
    wire next_bypass = ctrl_write ? avs_writedata[0] : sh_bypass;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Default to Identity Matrix (no color distortion on boot)
            sh_bypass <= 1'b0;
            sh_c00    <= Q4_12_ONE; sh_c01 <= 16'sd0;    sh_c02 <= 16'sd0;
            sh_c10    <= 16'sd0;    sh_c11 <= Q4_12_ONE; sh_c12 <= 16'sd0;
            sh_c20    <= 16'sd0;    sh_c21 <= 16'sd0;    sh_c22 <= Q4_12_ONE;
            sh_off_r  <= 10'sd0;    sh_off_g <= 10'sd0;  sh_off_b <= 10'sd0;

            act_bypass <= 1'b0;
            act_c00    <= Q4_12_ONE; act_c01 <= 16'sd0;    act_c02 <= 16'sd0;
            act_c10    <= 16'sd0;    act_c11 <= Q4_12_ONE; act_c12 <= 16'sd0;
            act_c20    <= 16'sd0;    act_c21 <= 16'sd0;    act_c22 <= Q4_12_ONE;
            act_off_r  <= 10'sd0;    act_off_g <= 10'sd0;  act_off_b <= 10'sd0;

            commit_pending <= 1'b0;
            vsync_d        <= 1'b0;
            avs_readdata   <= 32'd0;
        end else begin
            vsync_d <= vsync_in;

            // 1. Avalon-MM Write to Shadow Registers
            if (avs_write) begin
                case (avs_address)
                    4'h0: begin
                        sh_bypass <= avs_writedata[0];
                        if (avs_writedata[1] && !avs_writedata[2])
                            commit_pending <= 1'b1;
                    end
                    4'h1: sh_c00   <= avs_writedata[15:0];
                    4'h2: sh_c01   <= avs_writedata[15:0];
                    4'h3: sh_c02   <= avs_writedata[15:0];
                    4'h4: sh_c10   <= avs_writedata[15:0];
                    4'h5: sh_c11   <= avs_writedata[15:0];
                    4'h6: sh_c12   <= avs_writedata[15:0];
                    4'h7: sh_c20   <= avs_writedata[15:0];
                    4'h8: sh_c21   <= avs_writedata[15:0];
                    4'h9: sh_c22   <= avs_writedata[15:0];
                    4'hA: sh_off_r <= avs_writedata[9:0];
                    4'hB: sh_off_g <= avs_writedata[9:0];
                    4'hC: sh_off_b <= avs_writedata[9:0];
                    default: ;
                endcase
            end

            // 2. Atomic Shadow -> Active Update (on vsync rising edge or force_update)
            if (do_update) begin
                act_bypass     <= next_bypass;
                act_c00        <= sh_c00;
                act_c01        <= sh_c01;
                act_c02        <= sh_c02;
                act_c10        <= sh_c10;
                act_c11        <= sh_c11;
                act_c12        <= sh_c12;
                act_c20        <= sh_c20;
                act_c21        <= sh_c21;
                act_c22        <= sh_c22;
                act_off_r      <= sh_off_r;
                act_off_g      <= sh_off_g;
                act_off_b      <= sh_off_b;
                commit_pending <= 1'b0;
            end

            // 3. Avalon-MM Read (1-cycle latency, sign-extended for signed coeffs)
            if (avs_read) begin
                case (avs_address)
                    4'h0: avs_readdata <= {30'd0, commit_pending, act_bypass};
                    4'h1: avs_readdata <= {{16{sh_c00[15]}}, sh_c00};
                    4'h2: avs_readdata <= {{16{sh_c01[15]}}, sh_c01};
                    4'h3: avs_readdata <= {{16{sh_c02[15]}}, sh_c02};
                    4'h4: avs_readdata <= {{16{sh_c10[15]}}, sh_c10};
                    4'h5: avs_readdata <= {{16{sh_c11[15]}}, sh_c11};
                    4'h6: avs_readdata <= {{16{sh_c12[15]}}, sh_c12};
                    4'h7: avs_readdata <= {{16{sh_c20[15]}}, sh_c20};
                    4'h8: avs_readdata <= {{16{sh_c21[15]}}, sh_c21};
                    4'h9: avs_readdata <= {{16{sh_c22[15]}}, sh_c22};
                    4'hA: avs_readdata <= {{22{sh_off_r[9]}}, sh_off_r};
                    4'hB: avs_readdata <= {{22{sh_off_g[9]}}, sh_off_g};
                    4'hC: avs_readdata <= {{22{sh_off_b[9]}}, sh_off_b};
                    4'hD: avs_readdata <= IP_ID_VAL;
                    default: avs_readdata <= 32'd0;
                endcase
            end
        end
    end

    // Instantiate core 3-stage pipelined Color Correction IP
    color_correction_core u_core (
        .clk       (clk),
        .rst_n     (rst_n),
        .bypass    (act_bypass),
        .valid_in  (valid_in),
        .hsync_in  (hsync_in),
        .vsync_in  (vsync_in),
        .r_in      (r_in),
        .g_in      (g_in),
        .b_in      (b_in),
        .c00       (act_c00), .c01(act_c01), .c02(act_c02),
        .c10       (act_c10), .c11(act_c11), .c12(act_c12),
        .c20       (act_c20), .c21(act_c21), .c22(act_c22),
        .offset_r  (act_off_r),
        .offset_g  (act_off_g),
        .offset_b  (act_off_b),
        .valid_out (valid_out),
        .hsync_out (hsync_out),
        .vsync_out (vsync_out),
        .r_out     (r_out),
        .g_out     (g_out),
        .b_out     (b_out)
    );

endmodule
