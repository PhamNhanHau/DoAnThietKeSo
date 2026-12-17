`timescale 1ns / 1ps

// =============================================================================
// Module: lut_srgb_gamma_12b
// Description:
//   IEC 61966-2-1 Linear 12-bit -> sRGB 8-bit Gamma LUT (gamma ~ 1/2.2).
//   Uses three 4096x8-bit synchronous ROMs (inferred as M10K BRAM on Cyclone V).
//   Pipeline Latency: 1 clock cycle (identical whether enable is 0 or 1).
// =============================================================================
module lut_srgb_gamma_12b #(
    parameter LUT_FILE = "src/lut_srgb_gamma_12b.hex"
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,

    input  wire        valid_in,
    input  wire        hsync_in,
    input  wire        vsync_in,
    input  wire [11:0] r_in,
    input  wire [11:0] g_in,
    input  wire [11:0] b_in,

    output reg         valid_out,
    output reg         hsync_out,
    output reg         vsync_out,
    output wire [7:0]  r_out,
    output wire [7:0]  g_out,
    output wire [7:0]  b_out
);

    (* romstyle = "M10K" *) reg [7:0] lut_r [0:4095];
    (* romstyle = "M10K" *) reg [7:0] lut_g [0:4095];
    (* romstyle = "M10K" *) reg [7:0] lut_b [0:4095];

    initial begin
        $readmemh(LUT_FILE, lut_r);
        $readmemh(LUT_FILE, lut_g);
        $readmemh(LUT_FILE, lut_b);
    end

    reg [7:0] rom_r, rom_g, rom_b;
    reg [7:0] byp_r, byp_g, byp_b;
    reg       en_d;

    // Synchronous ROM read (no async reset on ROM output for clean M10K inference)
    always @(posedge clk) begin
        rom_r <= lut_r[r_in];
        rom_g <= lut_g[g_in];
        rom_b <= lut_b[b_in];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            hsync_out <= 1'b0;
            vsync_out <= 1'b0;
            byp_r     <= 8'd0;
            byp_g     <= 8'd0;
            byp_b     <= 8'd0;
            en_d      <= 1'b0;
        end else begin
            valid_out <= valid_in;
            hsync_out <= hsync_in;
            vsync_out <= vsync_in;
            byp_r     <= r_in[11:4];
            byp_g     <= g_in[11:4];
            byp_b     <= b_in[11:4];
            en_d      <= enable;
        end
    end

    assign r_out = en_d ? rom_r : byp_r;
    assign g_out = en_d ? rom_g : byp_g;
    assign b_out = en_d ? rom_b : byp_b;

endmodule
