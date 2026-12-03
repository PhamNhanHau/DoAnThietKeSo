`timescale 1ns / 1ps

// =============================================================================
// Module: color_correction_core
// Description:
//   Real-time 3x3 Color Correction Matrix (CCM) IP Core with 3-stage pipeline.
//   Supports fixed-point Q4.12 signed matrix coefficients (1.0 = 4096),
//   signed 10-bit per-channel brightness/black-level offsets, rounding,
//   saturation to [0, 255], and bypass mode.
//
// Formula:
//   R_out = clamp(round((c00*R + c01*G + c02*B)/4096) + offset_r, 0, 255)
//   G_out = clamp(round((c10*R + c11*G + c12*B)/4096) + offset_g, 0, 255)
//   B_out = clamp(round((c20*R + c21*G + c22*B)/4096) + offset_b, 0, 255)
//
// Pipeline Latency: 3 clock cycles
// Throughput:       1 pixel / clock cycle
// =============================================================================
module color_correction_core (
    input  wire        clk,
    input  wire        rst_n,      // Active-low synchronous/asynchronous reset
    input  wire        bypass,     // 1: bypass CCM, 0: apply CCM

    // Video stream input (RGB888)
    input  wire        valid_in,
    input  wire        hsync_in,
    input  wire        vsync_in,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,

    // 3x3 Color Correction Matrix coefficients (signed Q4.12, 1.0 = 16'sd4096)
    input  wire signed [15:0] c00, c01, c02,
    input  wire signed [15:0] c10, c11, c12,
    input  wire signed [15:0] c20, c21, c22,

    // Per-channel offsets (signed 10-bit, range [-512, +511])
    input  wire signed [9:0]  offset_r,
    input  wire signed [9:0]  offset_g,
    input  wire signed [9:0]  offset_b,

    // Video stream output (RGB888, aligned with 3-cycle latency)
    output reg         valid_out,
    output reg         hsync_out,
    output reg         vsync_out,
    output reg  [7:0]  r_out,
    output reg  [7:0]  g_out,
    output reg  [7:0]  b_out
);

    // Fractional bits for Q4.12 format
    localparam integer FRAC_BITS = 12;
    localparam signed [27:0] ROUND_CONST = 28'sd2048; // 0.5 in Q4.12

    // Convert unsigned 8-bit RGB to signed 9-bit positive integers
    wire signed [8:0] r_s = $signed({1'b0, r_in});
    wire signed [8:0] g_s = $signed({1'b0, g_in});
    wire signed [8:0] b_s = $signed({1'b0, b_in});

    // -------------------------------------------------------------------------
    // Stage 1: 9 Multiplications (16-bit signed * 9-bit signed = 25-bit signed)
    // -------------------------------------------------------------------------
    reg signed [24:0] m00, m01, m02;
    reg signed [24:0] m10, m11, m12;
    reg signed [24:0] m20, m21, m22;

    reg signed [9:0]  off_r_s1, off_g_s1, off_b_s1;
    reg [7:0]         r_byp_s1, g_byp_s1, b_byp_s1;
    reg               bypass_s1;
    reg               valid_s1, hsync_s1, vsync_s1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m00 <= 25'sd0; m01 <= 25'sd0; m02 <= 25'sd0;
            m10 <= 25'sd0; m11 <= 25'sd0; m12 <= 25'sd0;
            m20 <= 25'sd0; m21 <= 25'sd0; m22 <= 25'sd0;
            off_r_s1  <= 10'sd0; off_g_s1  <= 10'sd0; off_b_s1  <= 10'sd0;
            r_byp_s1  <= 8'd0;   g_byp_s1  <= 8'd0;   b_byp_s1  <= 8'd0;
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
    reg signed [27:0] sum_r_s2, sum_g_s2, sum_b_s2;
    reg [7:0]         r_byp_s2, g_byp_s2, b_byp_s2;
    reg               bypass_s2;
    reg               valid_s2, hsync_s2, vsync_s2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sum_r_s2  <= 28'sd0;
            sum_g_s2  <= 28'sd0;
            sum_b_s2  <= 28'sd0;
            r_byp_s2  <= 8'd0; g_byp_s2 <= 8'd0; b_byp_s2 <= 8'd0;
            bypass_s2 <= 1'b0;
            valid_s2  <= 1'b0; hsync_s2 <= 1'b0; vsync_s2 <= 1'b0;
        end else begin
            sum_r_s2 <= {{3{m00[24]}}, m00} + {{3{m01[24]}}, m01} + {{3{m02[24]}}, m02}
                      + ({{6{off_r_s1[9]}}, off_r_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

            sum_g_s2 <= {{3{m10[24]}}, m10} + {{3{m11[24]}}, m11} + {{3{m12[24]}}, m12}
                      + ({{6{off_g_s1[9]}}, off_g_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

            sum_b_s2 <= {{3{m20[24]}}, m20} + {{3{m21[24]}}, m21} + {{3{m22[24]}}, m22}
                      + ({{6{off_b_s1[9]}}, off_b_s1, {FRAC_BITS{1'b0}}}) + ROUND_CONST;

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
    // Stage 3: Arithmetic Right Shift by 12 & Saturate/Clamp to [0, 255]
    // -------------------------------------------------------------------------
    wire signed [15:0] r_shifted = sum_r_s2[27:FRAC_BITS];
    wire signed [15:0] g_shifted = sum_g_s2[27:FRAC_BITS];
    wire signed [15:0] b_shifted = sum_b_s2[27:FRAC_BITS];

    function [7:0] clamp_u8;
        input signed [15:0] val;
        begin
            if (val < 16'sd0)
                clamp_u8 = 8'd0;
            else if (val > 16'sd255)
                clamp_u8 = 8'd255;
            else
                clamp_u8 = val[7:0];
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_out     <= 8'd0;
            g_out     <= 8'd0;
            b_out     <= 8'd0;
            valid_out <= 1'b0;
            hsync_out <= 1'b0;
            vsync_out <= 1'b0;
        end else begin
            if (bypass_s2) begin
                r_out <= r_byp_s2;
                g_out <= g_byp_s2;
                b_out <= b_byp_s2;
            end else begin
                r_out <= clamp_u8(r_shifted);
                g_out <= clamp_u8(g_shifted);
                b_out <= clamp_u8(b_shifted);
            end

            valid_out <= valid_s2;
            hsync_out <= hsync_s2;
            vsync_out <= vsync_s2;
        end
    end

endmodule
