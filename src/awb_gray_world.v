`timescale 1ns / 1ps

// =============================================================================
// Module: awb_gray_world
// Description:
//   Hardware Auto White Balance (Gray World) engine.
//   Accumulates R, G, B channel sums and active pixel count over each frame.
//   On vsync rising edge (vertical blanking), latches frame statistics and
//   computes Q4.12 per-channel gains using a 0-DSP sequential restoring divider:
//     gain_c = clamp(floor(((sum_r + sum_g + sum_b) << 12) / (3 * sum_c)), 2048, 8192)
//   Gain range: [0.5, 2.0] in signed Q4.12 (1.0 = 16'sd4096).
// =============================================================================
module awb_gray_world (
    input  wire        clk,
    input  wire        rst_n,

    // Video stream tap (e.g., post-Degamma linear RGB888)
    input  wire        valid_in,
    input  wire        vsync_in,
    input  wire [7:0]  r_in,
    input  wire [7:0]  g_in,
    input  wire [7:0]  b_in,

    // Latched completed-frame statistics (readable via Avalon-MM)
    output reg  [31:0] stat_sum_r,
    output reg  [31:0] stat_sum_g,
    output reg  [31:0] stat_sum_b,
    output reg  [23:0] stat_pix_cnt,

    // Computed Q4.12 gains (1.0 = 4096, clamped to [2048, 8192])
    output reg  signed [15:0] gain_r,
    output reg  signed [15:0] gain_g,
    output reg  signed [15:0] gain_b,
    output reg                gains_valid
);

    localparam signed [15:0] GAIN_ONE = 16'sd4096;
    localparam signed [15:0] GAIN_MIN = 16'sd2048; // 0.5
    localparam signed [15:0] GAIN_MAX = 16'sd8192; // 2.0

    localparam [2:0] S_IDLE  = 3'd0,
                     S_PREP  = 3'd1,
                     S_DIV   = 3'd2,
                     S_STORE = 3'd3,
                     S_DONE  = 3'd4;

    // Frame accumulators
    reg [31:0] acc_r, acc_g, acc_b;
    reg [23:0] acc_cnt;
    reg        vsync_d;
    wire       vsync_rising = vsync_in & ~vsync_d;

    // Divider FSM registers
    reg [2:0]  state;
    reg [1:0]  ch;        // 0: R, 1: G, 2: B
    reg [3:0]  bit_idx;   // 12 down to 0
    reg [34:0] rem;
    reg [34:0] d_reg;
    reg [12:0] quot;

    // Combinational helpers for S_PREP
    wire [33:0] total_sum = {2'b00, stat_sum_r} + {2'b00, stat_sum_g} + {2'b00, stat_sum_b};
    wire [31:0] sum_c     = (ch == 2'd0) ? stat_sum_r :
                            (ch == 2'd1) ? stat_sum_g : stat_sum_b;
    wire [33:0] denom     = {1'b0, sum_c, 1'b0} + {2'b00, sum_c}; // 3 * sum_c

    task write_ch_gain;
        input [1:0]         channel;
        input signed [15:0] val;
        begin
            case (channel)
                2'd0: gain_r <= val;
                2'd1: gain_g <= val;
                default: gain_b <= val;
            endcase
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_r        <= 32'd0;
            acc_g        <= 32'd0;
            acc_b        <= 32'd0;
            acc_cnt      <= 24'd0;
            vsync_d      <= 1'b0;

            stat_sum_r   <= 32'd0;
            stat_sum_g   <= 32'd0;
            stat_sum_b   <= 32'd0;
            stat_pix_cnt <= 24'd0;

            gain_r       <= GAIN_ONE;
            gain_g       <= GAIN_ONE;
            gain_b       <= GAIN_ONE;
            gains_valid  <= 1'b0;

            state        <= S_IDLE;
            ch           <= 2'd0;
            bit_idx      <= 4'd0;
            rem          <= 35'd0;
            d_reg        <= 35'd0;
            quot         <= 13'd0;
        end else begin
            vsync_d     <= vsync_in;
            gains_valid <= 1'b0;

            // 1. Frame Accumulation & vsync Latch
            if (vsync_rising) begin
                stat_sum_r   <= acc_r;
                stat_sum_g   <= acc_g;
                stat_sum_b   <= acc_b;
                stat_pix_cnt <= acc_cnt;

                acc_r   <= 32'd0;
                acc_g   <= 32'd0;
                acc_b   <= 32'd0;
                acc_cnt <= 24'd0;

                if (acc_cnt != 24'd0) begin
                    ch    <= 2'd0;
                    state <= S_PREP;
                end else begin
                    state <= S_DONE;
                end
            end else if (valid_in) begin
                acc_r   <= acc_r + {24'd0, r_in};
                acc_g   <= acc_g + {24'd0, g_in};
                acc_b   <= acc_b + {24'd0, b_in};
                acc_cnt <= acc_cnt + 24'd1;
            end

            // 2. Sequential 13-cycle Restoring Divider FSM
            case (state)
                S_IDLE: begin
                    // Wait for vsync_rising
                end

                S_PREP: begin
                    if (sum_c == 32'd0 || total_sum == 34'd0) begin
                        write_ch_gain(ch, GAIN_ONE);
                        if (ch == 2'd2)
                            state <= S_DONE;
                        else
                            ch <= ch + 2'd1;
                    end else if ({1'b0, total_sum} >= {denom, 1'b0}) begin
                        // total_sum / (3*sum_c) >= 2.0 -> clamp to +2.0 (8192)
                        write_ch_gain(ch, GAIN_MAX);
                        if (ch == 2'd2)
                            state <= S_DONE;
                        else
                            ch <= ch + 2'd1;
                    end else if ({total_sum, 1'b0} <= {1'b0, denom}) begin
                        // total_sum / (3*sum_c) <= 0.5 -> clamp to +0.5 (2048)
                        write_ch_gain(ch, GAIN_MIN);
                        if (ch == 2'd2)
                            state <= S_DONE;
                        else
                            ch <= ch + 2'd1;
                    end else begin
                        rem     <= {1'b0, total_sum};
                        d_reg   <= {1'b0, denom};
                        quot    <= 13'd0;
                        bit_idx <= 4'd12;
                        state   <= S_DIV;
                    end
                end

                S_DIV: begin
                    if (rem >= d_reg) begin
                        quot[bit_idx] <= 1'b1;
                        rem           <= (rem - d_reg) << 1;
                    end else begin
                        quot[bit_idx] <= 1'b0;
                        rem           <= rem << 1;
                    end

                    if (bit_idx == 4'd0)
                        state <= S_STORE;
                    else
                        bit_idx <= bit_idx - 4'd1;
                end

                S_STORE: begin
                    write_ch_gain(ch, $signed({3'b000, quot}));
                    if (ch == 2'd2)
                        state <= S_DONE;
                    else begin
                        ch    <= ch + 2'd1;
                        state <= S_PREP;
                    end
                end

                S_DONE: begin
                    gains_valid <= 1'b1;
                    state       <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
