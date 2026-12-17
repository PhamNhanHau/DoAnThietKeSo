`timescale 1ns / 1ps

// =============================================================================
// Module: color_correction_core_12b
// Description:
//   Real-time 3x3 Color Correction Matrix (CCM) IP Core for 12-bit linear RGB
//   with 3-stage pipeline.
//   Supports fixed-point Q4.12 signed matrix coefficients (1.0 = 4096),
//   signed 14-bit per-channel offsets (range [-8192, +8191]), rounding (+2048),
//   saturation to [0, 4095], and 3-cycle latency-matched bypass mode.
//
// Pipeline Latency: 3 clock cycles
// Throughput:       1 pixel / clock cycle
// =============================================================================
module color_correction_core_12b (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        bypass,

    // Video stream input (Linear RGB12)
    input  wire        valid_in,
    input  wire        hsync_in,
    input  wire        vsync_in,
    input  wire [11:0] r_in,
    input  wire [11:0] g_in,
    input  wire [11:0] b_in,

    // 3x3 Color Correction Matrix coefficients (signed Q4.12, 1.0 = 16'sd4096)
    input  wire signed [15:0] c00, c01, c02,
    input  wire signed [15:0] c10, c11, c12,
    input  wire signed [15:0] c20, c21, c22,

    // Per-channel offsets (signed 14-bit, range [-8192, +8191])
    input  wire signed [13:0] offset_r,
    input  wire signed [13:0] offset_g,
    input  wire signed [13:0] offset_b,

    // Video stream output (Linear RGB12, aligned with 3-cycle latency)
    output reg         valid_out,
    output reg         hsync_out,
    output reg         vsync_out,
    output reg  [11:0] r_out,
    output reg  [11:0] g_out,
    output reg  [11:0] b_out
);

    localparam integer FRAC_BITS = 12;
    localparam signed [31:0] ROUND_CONST = 32'sd2048; // 0.5 in Q4.12

    // Convert unsigned 12-bit RGB to signed 13-bit positive integers
    wire signed [12:0] r_s = $signed({1'b0, r_in});
    wire signed [12:0] g_s = $signed({1'b0, g_in});
    wire signed [12:0] b_s = $signed({1'b0, b_in});

    // -------------------------------------------------------------------------
    // Stage 1: 9 Multiplications (16-bit signed * 13-bit signed = 29-bit signed)
    // -------------------------------------------------------------------------
    reg signed [28:0] m00, m01, m02;
    reg signed [28:0] m10, m11, m12;
    reg signed [28:0] m20, m21, m22;

    reg signed [13:0] off_r_s1, off_g_s1, off_b_s1;
    reg [11:0]        r_byp_s1, g_byp_s1, b_byp_s1;
    reg               bypass_s1;
    reg               valid_s1, hsync_s1, vsync_s1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m00 <= 29'sd0; m01 <= 29'sd0; m02 <= 29'sd0;
            m10 <= 29'sd0; m11 <= 29'sd0; m12 <= 29'sd0;
            m20 <= 29'sd0; m21 <= 29'sd0; m22 <= 29'sd0;
            off_r_s1  <= 14'sd0; off_g_s1  <= 14'sd0; off_b_s1  <= 14'sd0;
            r_byp_s1  <= 12'd0;  g_byp_s1  <= 12'd0;  b_byp_s1  <= 12'd0;
            bypass_s1 <= 1'b0;
            valid_s1  <= 1'b0;   hsync_s1  <= 1'b0;   vsync_s1  <= 1'b0;
        end else begin
            m00 <= c00 * r_s;  m01 <= c01 * g_s;  m02 <= c02 * b_s;
            m10 <= c10 * r_s;  m11 <= c11 * g_s;  m12 <= c12 * b_s;
            m20 <= c20 * r_s;  m21 <= c21 * g_s;  m22 <= c22 * b_s;

            off_r_s1  <= offset_r;
            off_g_s1  <= offset_g;
            off_b_s1  <= offset_b;

            r_byp_s1  <= r_in;
            g_byp_s1  <= g_in;
            b_byp_s1  <= b_in;
            bypass_s1 <= bypass;

            valid_s1  <= valid_in;
            hsync_s1  <= hsync_in;
            vsync_s1  <= vsync_in;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2: Accumulate 3 products + Offset (scaled by 2^12) + Rounding
    // -------------------------------------------------------------------------
    reg signed [31:0] sum_r_s2, sum_g_s2, sum_b_s2;
    reg [11:0]        r_byp_s2, g_byp_s2, b_byp_s2;
    reg               bypass_s2;
    reg               valid_s2, hsync_s2, vsync_s2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sum_r_s2  <= 32'sd0;
            sum_g_s2  <= 32'sd0;
            sum_b_s2  <= 32'sd0;
            r_byp_s2  <= 12'd0; g_byp_s2 <= 12'd0; b_byp_s2 <= 12'd0;
            bypass_s2 <= 1'b0;
            valid_s2  <= 1'b0; hsync_s2 <= 1'b0; vsync_s2 <= 1'b0;
        end else begin
            sum_r_s2 <= {{3{m00[28]}}, m00} + {{3{m01[28]}}, m01} + {{3{m02[28]}}, m02}
                      + ({{6{off_r_s1[13]}}, off_r_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

            sum_g_s2 <= {{3{m10[28]}}, m10} + {{3{m11[28]}}, m11} + {{3{m12[28]}}, m12}
                      + ({{6{off_g_s1[13]}}, off_g_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

            sum_b_s2 <= {{3{m20[28]}}, m20} + {{3{m21[28]}}, m21} + {{3{m22[28]}}, m22}
                      + ({{6{off_b_s1[13]}}, off_b_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

            r_byp_s2  <= r_byp_s1;
            g_byp_s2  <= g_byp_s1;
            b_byp_s2  <= b_byp_s1;
            bypass_s2 <= bypass_s1;

            valid_s2  <= valid_s1;
            hsync_s2  <= hsync_s1;
            vsync_s2  <= vsync_s1;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 3: Arithmetic Right Shift by 12 & Saturate/Clamp to [0, 4095]
    // -------------------------------------------------------------------------
    wire signed [19:0] r_shifted = sum_r_s2[31:FRAC_BITS];
    wire signed [19:0] g_shifted = sum_g_s2[31:FRAC_BITS];
    wire signed [19:0] b_shifted = sum_b_s2[31:FRAC_BITS];

    function [11:0] clamp_u12;
        input signed [19:0] val;
        begin
            if (val < 20'sd0)
                clamp_u12 = 12'd0;
            else if (val > 20'sd4095)
                clamp_u12 = 12'd4095;
            else
                clamp_u12 = val[11:0];
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_out     <= 12'd0;
            g_out     <= 12'd0;
            b_out     <= 12'd0;
            valid_out <= 1'b0;
            hsync_out <= 1'b0;
            vsync_out <= 1'b0;
        end else begin
            if (bypass_s2) begin
                r_out <= r_byp_s2;
                g_out <= g_byp_s2;
                b_out <= b_byp_s2;
            end else begin
                r_out <= clamp_u12(r_shifted);
                g_out <= clamp_u12(g_shifted);
                b_out <= clamp_u12(b_shifted);
            end

            valid_out <= valid_s2;
            hsync_out <= hsync_s2;
            vsync_out <= vsync_s2;
        end
    end

endmodule
