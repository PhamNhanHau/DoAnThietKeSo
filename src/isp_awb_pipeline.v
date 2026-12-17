`timescale 1ns / 1ps

// =============================================================================
// Module: isp_awb_pipeline
// Description:
//   Complete Linear-Light Mini-ISP Color Pipeline with Hardware Auto White Balance:
//     lut_srgb_degamma (1 cyc) -> [awb_gray_world side-tap]
//                              -> color_correction_core (3 cyc)
//                              -> lut_srgb_gamma (1 cyc)
//   Total Video Latency: 5 clock cycles
//   Throughput:          1 pixel / clock cycle
//
// Register Map (Word-addressed avs_address[4:0], 32-bit data):
//   0x00 : CTRL        Write: [0]=bypass, [1]=commit, [2]=force_update,
//                             [3]=en_degamma, [4]=en_gamma, [5]=en_awb
//                      Read:  {26'd0, act_en_awb, act_en_gamma, act_en_degamma,
//                              1'b0, commit_pending, act_bypass}
//   0x01..0x09 : C00..C22 (signed Q4.12, default Identity 4096)
//   0x0A..0x0C : OFF_R/G/B (signed 10-bit, default 0)
//   0x0D : IP_ID       Read-only 32'hCC03_0001
//   0x10 : AWB_SUM_R   Read-only 32-bit
//   0x11 : AWB_SUM_G   Read-only 32-bit
//   0x12 : AWB_SUM_B   Read-only 32-bit
//   0x13 : AWB_PIX_CNT Read-only {8'd0, stat_pix_cnt[23:0]}
//   0x14 : AWB_GAIN_R  Read-only sign-extended Q4.12
//   0x15 : AWB_GAIN_G  Read-only sign-extended Q4.12
//   0x16 : AWB_GAIN_B  Read-only sign-extended Q4.12
// =============================================================================
module isp_awb_pipeline (
    input  wire        clk,
    input  wire        rst_n,

    // Avalon-MM Slave Control Interface (5-bit word address)
    input  wire [4:0]  avs_address,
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

    localparam [31:0] IP_ID_VAL = 32'hCC03_0001;
    localparam signed [15:0] Q4_12_ONE = 16'sd4096;

    // Shadow registers
    reg               sh_bypass;
    reg               sh_en_degamma;
    reg               sh_en_gamma;
    reg               sh_en_awb;
    reg signed [15:0] sh_c00, sh_c01, sh_c02;
    reg signed [15:0] sh_c10, sh_c11, sh_c12;
    reg signed [15:0] sh_c20, sh_c21, sh_c22;
    reg signed [9:0]  sh_off_r, sh_off_g, sh_off_b;

    // Active registers
    reg               act_bypass;
    reg               act_en_degamma;
    reg               act_en_gamma;
    reg               act_en_awb;
    reg signed [15:0] act_c00, act_c01, act_c02;
    reg signed [15:0] act_c10, act_c11, act_c12;
    reg signed [15:0] act_c20, act_c21, act_c22;
    reg signed [9:0]  act_off_r, act_off_g, act_off_b;

    reg commit_pending;
    reg vsync_d;

    wire vsync_rising = vsync_in & ~vsync_d;
    wire ctrl_write   = avs_write && (avs_address == 5'h00);
    wire force_update = ctrl_write && avs_writedata[2];
    wire do_update    = force_update || (commit_pending && vsync_rising);

    wire next_bypass     = ctrl_write ? avs_writedata[0] : sh_bypass;
    wire next_en_degamma = ctrl_write ? avs_writedata[3] : sh_en_degamma;
    wire next_en_gamma   = ctrl_write ? avs_writedata[4] : sh_en_gamma;
    wire next_en_awb     = ctrl_write ? avs_writedata[5] : sh_en_awb;

    reg [3:0] en_gamma_pipe;

    // AWB hardware outputs
    wire [31:0] awb_sum_r, awb_sum_g, awb_sum_b;
    wire [23:0] awb_pix_cnt;
    wire signed [15:0] awb_gain_r, awb_gain_g, awb_gain_b;
    wire awb_gains_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sh_bypass     <= 1'b0;
            sh_en_degamma <= 1'b0;
            sh_en_gamma   <= 1'b0;
            sh_en_awb     <= 1'b0;
            sh_c00        <= Q4_12_ONE; sh_c01 <= 16'sd0;    sh_c02 <= 16'sd0;
            sh_c10        <= 16'sd0;    sh_c11 <= Q4_12_ONE; sh_c12 <= 16'sd0;
            sh_c20        <= 16'sd0;    sh_c21 <= 16'sd0;    sh_c22 <= Q4_12_ONE;
            sh_off_r      <= 10'sd0;    sh_off_g <= 10'sd0;  sh_off_b <= 10'sd0;

            act_bypass     <= 1'b0;
            act_en_degamma <= 1'b0;
            act_en_gamma   <= 1'b0;
            act_en_awb     <= 1'b0;
            act_c00        <= Q4_12_ONE; act_c01 <= 16'sd0;    act_c02 <= 16'sd0;
            act_c10        <= 16'sd0;    act_c11 <= Q4_12_ONE; act_c12 <= 16'sd0;
            act_c20        <= 16'sd0;    act_c21 <= 16'sd0;    act_c22 <= Q4_12_ONE;
            act_off_r      <= 10'sd0;    act_off_g <= 10'sd0;  act_off_b <= 10'sd0;

            commit_pending <= 1'b0;
            vsync_d        <= 1'b0;
            avs_readdata   <= 32'd0;
            en_gamma_pipe  <= 4'b0000;
        end else begin
            vsync_d       <= vsync_in;
            en_gamma_pipe <= {en_gamma_pipe[2:0], act_en_gamma};

            // 1. Avalon-MM Write
            if (avs_write) begin
                case (avs_address)
                    5'h00: begin
                        sh_bypass     <= avs_writedata[0];
                        sh_en_degamma <= avs_writedata[3];
                        sh_en_gamma   <= avs_writedata[4];
                        sh_en_awb     <= avs_writedata[5];
                        if (avs_writedata[1] && !avs_writedata[2])
                            commit_pending <= 1'b1;
                    end
                    5'h01: sh_c00   <= avs_writedata[15:0];
                    5'h02: sh_c01   <= avs_writedata[15:0];
                    5'h03: sh_c02   <= avs_writedata[15:0];
                    5'h04: sh_c10   <= avs_writedata[15:0];
                    5'h05: sh_c11   <= avs_writedata[15:0];
                    5'h06: sh_c12   <= avs_writedata[15:0];
                    5'h07: sh_c20   <= avs_writedata[15:0];
                    5'h08: sh_c21   <= avs_writedata[15:0];
                    5'h09: sh_c22   <= avs_writedata[15:0];
                    5'h0A: sh_off_r <= avs_writedata[9:0];
                    5'h0B: sh_off_g <= avs_writedata[9:0];
                    5'h0C: sh_off_b <= avs_writedata[9:0];
                    default: ;
                endcase
            end

            // 2. Atomic Shadow -> Active Update
            if (do_update) begin
                act_bypass     <= next_bypass;
                act_en_degamma <= next_en_degamma;
                act_en_gamma   <= next_en_gamma;
                act_en_awb     <= next_en_awb;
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

            // 3. Avalon-MM Read
            if (avs_read) begin
                case (avs_address)
                    5'h00: avs_readdata <= {26'd0, act_en_awb, act_en_gamma, act_en_degamma, 1'b0, commit_pending, act_bypass};
                    5'h01: avs_readdata <= {{16{sh_c00[15]}}, sh_c00};
                    5'h02: avs_readdata <= {{16{sh_c01[15]}}, sh_c01};
                    5'h03: avs_readdata <= {{16{sh_c02[15]}}, sh_c02};
                    5'h04: avs_readdata <= {{16{sh_c10[15]}}, sh_c10};
                    5'h05: avs_readdata <= {{16{sh_c11[15]}}, sh_c11};
                    5'h06: avs_readdata <= {{16{sh_c12[15]}}, sh_c12};
                    5'h07: avs_readdata <= {{16{sh_c20[15]}}, sh_c20};
                    5'h08: avs_readdata <= {{16{sh_c21[15]}}, sh_c21};
                    5'h09: avs_readdata <= {{16{sh_c22[15]}}, sh_c22};
                    5'h0A: avs_readdata <= {{22{sh_off_r[9]}}, sh_off_r};
                    5'h0B: avs_readdata <= {{22{sh_off_g[9]}}, sh_off_g};
                    5'h0C: avs_readdata <= {{22{sh_off_b[9]}}, sh_off_b};
                    5'h0D: avs_readdata <= IP_ID_VAL;
                    5'h10: avs_readdata <= awb_sum_r;
                    5'h11: avs_readdata <= awb_sum_g;
                    5'h12: avs_readdata <= awb_sum_b;
                    5'h13: avs_readdata <= {8'd0, awb_pix_cnt};
                    5'h14: avs_readdata <= {{16{awb_gain_r[15]}}, awb_gain_r};
                    5'h15: avs_readdata <= {{16{awb_gain_g[15]}}, awb_gain_g};
                    5'h16: avs_readdata <= {{16{awb_gain_b[15]}}, awb_gain_b};
                    default: avs_readdata <= 32'd0;
                endcase
            end
        end
    end

    // Stage 1 (1 cycle): Degamma LUT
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

    // Side-tap: Hardware Gray World AWB Engine on post-Degamma stream
    awb_gray_world u_awb (
        .clk          (clk),
        .rst_n        (rst_n),
        .valid_in     (deg_valid),
        .vsync_in     (deg_vsync),
        .r_in         (deg_r),
        .g_in         (deg_g),
        .b_in         (deg_b),
        .stat_sum_r   (awb_sum_r),
        .stat_sum_g   (awb_sum_g),
        .stat_sum_b   (awb_sum_b),
        .stat_pix_cnt (awb_pix_cnt),
        .gain_r       (awb_gain_r),
        .gain_g       (awb_gain_g),
        .gain_b       (awb_gain_b),
        .gains_valid  (awb_gains_valid)
    );

    // Mux between Hardware AWB diagonal gains and Manual CCM
    wire signed [15:0] core_c00 = act_en_awb ? awb_gain_r : act_c00;
    wire signed [15:0] core_c01 = act_en_awb ? 16'sd0     : act_c01;
    wire signed [15:0] core_c02 = act_en_awb ? 16'sd0     : act_c02;
    wire signed [15:0] core_c10 = act_en_awb ? 16'sd0     : act_c10;
    wire signed [15:0] core_c11 = act_en_awb ? awb_gain_g : act_c11;
    wire signed [15:0] core_c12 = act_en_awb ? 16'sd0     : act_c12;
    wire signed [15:0] core_c20 = act_en_awb ? 16'sd0     : act_c20;
    wire signed [15:0] core_c21 = act_en_awb ? 16'sd0     : act_c21;
    wire signed [15:0] core_c22 = act_en_awb ? awb_gain_b : act_c22;

    wire signed [9:0]  core_off_r = act_en_awb ? 10'sd0 : act_off_r;
    wire signed [9:0]  core_off_g = act_en_awb ? 10'sd0 : act_off_g;
    wire signed [9:0]  core_off_b = act_en_awb ? 10'sd0 : act_off_b;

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
        .c00       (core_c00), .c01(core_c01), .c02(core_c02),
        .c10       (core_c10), .c11(core_c11), .c12(core_c12),
        .c20       (core_c20), .c21(core_c21), .c22(core_c22),
        .offset_r  (core_off_r),
        .offset_g  (core_off_g),
        .offset_b  (core_off_b),
        .valid_out (ccm_valid),
        .hsync_out (ccm_hsync),
        .vsync_out (ccm_vsync),
        .r_out     (ccm_r),
        .g_out     (ccm_g),
        .b_out     (ccm_b)
    );

    // Stage 5 (1 cycle): Gamma LUT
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
