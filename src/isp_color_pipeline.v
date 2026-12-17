`timescale 1ns / 1ps

// =============================================================================
// Module: isp_color_pipeline
// Description:
//   Linear-light ISP Color Correction Pipeline wrapping:
//     lut_srgb_degamma (1 cycle) -> color_correction_core (3 cycles) -> lut_srgb_gamma (1 cycle)
//   Total Pipeline Latency: 5 clock cycles
//   Throughput:             1 pixel / clock cycle
//
//   Features Avalon-MM Slave configuration with double-buffered
//   (shadow -> active) registers synchronized to vsync_in to prevent tearing.
//
// Register Map (Word-addressed avs_address[3:0], 32-bit data):
//   0x0 : CTRL   Write: [0]=bypass, [1]=commit (arm vsync update),
//                       [2]=force_update, [3]=en_degamma, [4]=en_gamma
//                Read:  {27'd0, act_en_gamma, act_en_degamma, 1'b0, commit_pending, act_bypass}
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
//   0xD : IP_ID  Read-only 32'hCC02_0001
// =============================================================================
module isp_color_pipeline (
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

    // Video Stream Output (RGB888, 5-cycle latency)
    output wire        valid_out,
    output wire        hsync_out,
    output wire        vsync_out,
    output wire [7:0]  r_out,
    output wire [7:0]  g_out,
    output wire [7:0]  b_out
);

    localparam [31:0] IP_ID_VAL = 32'hCC02_0001;
    localparam signed [15:0] Q4_12_ONE = 16'sd4096;

    // Shadow registers (written by CPU via Avalon-MM at any time)
    reg               sh_bypass;
    reg               sh_en_degamma;
    reg               sh_en_gamma;
    reg signed [15:0] sh_c00, sh_c01, sh_c02;
    reg signed [15:0] sh_c10, sh_c11, sh_c12;
    reg signed [15:0] sh_c20, sh_c21, sh_c22;
    reg signed [9:0]  sh_off_r, sh_off_g, sh_off_b;

    // Active registers (latched atomically on vsync rising edge or force_update)
    reg               act_bypass;
    reg               act_en_degamma;
    reg               act_en_gamma;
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

    // Next shadow control values when force_update and CTRL bits are written together
    wire next_bypass     = ctrl_write ? avs_writedata[0] : sh_bypass;
    wire next_en_degamma = ctrl_write ? avs_writedata[3] : sh_en_degamma;
    wire next_en_gamma   = ctrl_write ? avs_writedata[4] : sh_en_gamma;

    // 4-stage shift register to align act_en_gamma with 1-cycle Degamma + 3-cycle CCM
    reg [3:0] en_gamma_pipe;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sh_bypass     <= 1'b0;
            sh_en_degamma <= 1'b0;
            sh_en_gamma   <= 1'b0;
            sh_c00        <= Q4_12_ONE; sh_c01 <= 16'sd0;    sh_c02 <= 16'sd0;
            sh_c10        <= 16'sd0;    sh_c11 <= Q4_12_ONE; sh_c12 <= 16'sd0;
            sh_c20        <= 16'sd0;    sh_c21 <= 16'sd0;    sh_c22 <= Q4_12_ONE;
            sh_off_r      <= 10'sd0;    sh_off_g <= 10'sd0;  sh_off_b <= 10'sd0;

            act_bypass     <= 1'b0;
            act_en_degamma <= 1'b0;
            act_en_gamma   <= 1'b0;
            act_c00        <= Q4_12_ONE; act_c01 <= 16'sd0;    act_c02 <= 16'sd0;
            act_c10        <= 16'sd0;    act_c11 <= Q4_12_ONE; act_c12 <= 16'sd0;
            act_c20        <= 16'sd0;    act_c21 <= 16'sd0;    act_c22 <= Q4_12_ONE;
            act_off_r      <= 10'sd0;    act_off_g <= 10'sd0;  act_off_b <= 10'sd0;

            commit_pending <= 1'b0;
            vsync_d        <= 1'b0;
            avs_readdata   <= 32'd0;
            en_gamma_pipe  <= 4'b0000;
        end else begin
            vsync_d <= vsync_in;

            // Align gamma enable with the pixel that entered degamma 4 cycles earlier
            en_gamma_pipe <= {en_gamma_pipe[2:0], act_en_gamma};

            // 1. Avalon-MM Write to Shadow Registers
            if (avs_write) begin
                case (avs_address)
                    4'h0: begin
                        sh_bypass     <= avs_writedata[0];
                        sh_en_degamma <= avs_writedata[3];
                        sh_en_gamma   <= avs_writedata[4];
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
                act_en_degamma <= next_en_degamma;
                act_en_gamma   <= next_en_gamma;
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
                    4'h0: avs_readdata <= {27'd0, act_en_gamma, act_en_degamma, 1'b0, commit_pending, act_bypass};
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

    // Stage 1 (1 cycle): sRGB -> Linear Degamma LUT
    wire       deg_valid, deg_hsync, deg_vsync;
    wire [7:0] deg_r, deg_g, deg_b;

    lut_srgb_degamma u_degamma (
        .clk       (clk),
        .rst_n     (rst_n),
        .enable    (act_en_degamma),
        .valid_in  (valid_in),
        .hsync_in  (hsync_in),
        .vsync_in  (vsync_in),
        .r_in      (r_in),
        .g_in      (g_in),
        .b_in      (b_in),
        .valid_out (deg_valid),
        .hsync_out (deg_hsync),
        .vsync_out (deg_vsync),
        .r_out     (deg_r),
        .g_out     (deg_g),
        .b_out     (deg_b)
    );

    // Stage 2..4 (3 cycles): 3x3 Color Correction Matrix Core
    wire       ccm_valid, ccm_hsync, ccm_vsync;
    wire [7:0] ccm_r, ccm_g, ccm_b;

    color_correction_core u_core (
        .clk       (clk),
        .rst_n     (rst_n),
        .bypass    (act_bypass),
        .valid_in  (deg_valid),
        .hsync_in  (deg_hsync),
        .vsync_in  (deg_vsync),
        .r_in      (deg_r),
        .g_in      (deg_g),
        .b_in      (deg_b),
        .c00       (act_c00), .c01(act_c01), .c02(act_c02),
        .c10       (act_c10), .c11(act_c11), .c12(act_c12),
        .c20       (act_c20), .c21(act_c21), .c22(act_c22),
        .offset_r  (act_off_r),
        .offset_g  (act_off_g),
        .offset_b  (act_off_b),
        .valid_out (ccm_valid),
        .hsync_out (ccm_hsync),
        .vsync_out (ccm_vsync),
        .r_out     (ccm_r),
        .g_out     (ccm_g),
        .b_out     (ccm_b)
    );

    // Stage 5 (1 cycle): Linear -> sRGB Gamma LUT
    lut_srgb_gamma u_gamma (
        .clk       (clk),
        .rst_n     (rst_n),
        .enable    (en_gamma_pipe[3]),
        .valid_in  (ccm_valid),
        .hsync_in  (ccm_hsync),
        .vsync_in  (ccm_vsync),
        .r_in      (ccm_r),
        .g_in      (ccm_g),
        .b_in      (ccm_b),
        .valid_out (valid_out),
        .hsync_out (hsync_out),
        .vsync_out (vsync_out),
        .r_out     (r_out),
        .g_out     (g_out),
        .b_out     (b_out)
    );

endmodule
