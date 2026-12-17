`timescale 1ns / 1ps

// =============================================================================
// Module: awb_robust_gray_world
// Description:
//   Robust Hardware Auto White Balance (Gray World) engine for 12-bit linear RGB.
//   Enhancements over basic Gray World:
//     1. 2-Stage Pipelined Outlier Pixel Filter (0-DSP): excludes near-black
//        (max < 64), near-saturated/clipped (max > 3900), and highly chromatic
//        pixels (max - min > 0.75 * max) when en_filter=1.
//     2. Pipelined 0-DSP Sequential Restoring Divider FSM on vsync_rising:
//        raw_gain_c = clamp(floor(((sum_r+sum_g+sum_b)<<12)/(3*sum_c)), 2048, 8192)
//     3. Dedicated-cycle Temporal IIR Smoothing (0-DSP) across frames:
//        iir_shift=0: raw; 1: (prev+raw+1)>>1; 2: (3*prev+raw+2)>>2; 3: (7*prev+raw+4)>>3
// =============================================================================
module awb_robust_gray_world (
    input  wire        clk,
    input  wire        rst_n,

    // Control
    input  wire        en_filter,
    input  wire [1:0]  iir_shift,

    // Video stream tap (12-bit post-Degamma linear RGB)
    input  wire        valid_in,
    input  wire        vsync_in,
    input  wire [11:0] r_in,
    input  wire [11:0] g_in,
    input  wire [11:0] b_in,

    // Latched completed-frame statistics (scaled [35:4] for 32-bit Avalon-MM)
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

    localparam [3:0] S_IDLE  = 4'd0,
                     S_SUM   = 4'd1,
                     S_MUX   = 4'd2,
                     S_CMP   = 4'd3,
                     S_PREP  = 4'd4,
                     S_DIV   = 4'd5,
                     S_STORE = 4'd6,
                     S_IIR   = 4'd7,
                     S_DONE  = 4'd8;

    // 2-Stage Pipelined 0-DSP Outlier Pixel Filter
    wire [11:0] max_rg_s0  = (r_in >= g_in) ? r_in : g_in;
    wire [11:0] max_rgb_s0 = (max_rg_s0 >= b_in) ? max_rg_s0 : b_in;
    wire [11:0] min_rg_s0  = (r_in <= g_in) ? r_in : g_in;
    wire [11:0] min_rgb_s0 = (min_rg_s0 <= b_in) ? min_rg_s0 : b_in;

    reg [11:0] pix_r_d1, pix_g_d1, pix_b_d1;
    reg        valid_d1;
    reg [11:0] max_rgb_d1, min_rgb_d1;

    wire [11:0] chroma_s1    = max_rgb_d1 - min_rgb_d1;
    wire [12:0] sat_limit_s1 = {1'b0, max_rgb_d1[11:1]} + {2'b00, max_rgb_d1[11:2]}; // ~0.75 * max_rgb
    wire        pix_ok_s1    = (!en_filter) ||
                               ((max_rgb_d1 >= 12'd64) && (max_rgb_d1 <= 12'd3900) && ({1'b0, chroma_s1} <= sat_limit_s1));

    reg [11:0] pix_r_d2, pix_g_d2, pix_b_d2;
    reg        pix_ok_valid_d2;
    reg        vsync_d1, vsync_d2, vsync_d3;
    wire       vsync_rising = vsync_d2 & ~vsync_d3;

    // Full-precision 36-bit frame accumulators & latched copies
    reg [35:0] acc_r, acc_g, acc_b;
    reg [23:0] acc_cnt;
    reg [35:0] lat_r, lat_g, lat_b;

    // Pipelined Divider & IIR FSM registers
    reg [3:0]         state;
    reg [1:0]         ch;           // 0: R, 1: G, 2: B
    reg [3:0]         bit_idx;      // 12 down to 0
    reg [37:0]        total_reg;
    reg [37:0]        denom_reg;
    reg               sum_c_zero;
    reg               total_zero;
    reg               cmp_max;
    reg               cmp_min;
    reg [38:0]        rem;
    reg [38:0]        d_reg;
    reg [12:0]        quot;
    reg signed [15:0] raw_gain_reg;

    wire [35:0] sum_c = (ch == 2'd0) ? lat_r :
                        (ch == 2'd1) ? lat_g : lat_b;

    function signed [15:0] apply_iir;
        input signed [15:0] prev_g;
        input signed [15:0] raw_g;
        input        [1:0]  shift_sel;
        reg signed [19:0] p_ext;
        reg signed [19:0] r_ext;
        reg signed [19:0] blended;
        begin
            p_ext = {{4{prev_g[15]}}, prev_g};
            r_ext = {{4{raw_g[15]}}, raw_g};
            case (shift_sel)
                2'd0: blended = r_ext;
                2'd1: blended = (p_ext + r_ext + 20'sd1) >>> 1;
                2'd2: blended = ((p_ext <<< 2) - p_ext + r_ext + 20'sd2) >>> 2;
                2'd3: blended = ((p_ext <<< 3) - p_ext + r_ext + 20'sd4) >>> 3;
            endcase
            apply_iir = blended[15:0];
        end
    endfunction

    task write_ch_gain_iir;
        input [1:0]         channel;
        input signed [15:0] raw_val;
        begin
            case (channel)
                2'd0: gain_r <= apply_iir(gain_r, raw_val, iir_shift);
                2'd1: gain_g <= apply_iir(gain_g, raw_val, iir_shift);
                default: gain_b <= apply_iir(gain_b, raw_val, iir_shift);
            endcase
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pix_r_d1        <= 12'd0;
            pix_g_d1        <= 12'd0;
            pix_b_d1        <= 12'd0;
            valid_d1        <= 1'b0;
            max_rgb_d1      <= 12'd0;
            min_rgb_d1      <= 12'd0;

            pix_r_d2        <= 12'd0;
            pix_g_d2        <= 12'd0;
            pix_b_d2        <= 12'd0;
            pix_ok_valid_d2 <= 1'b0;
            vsync_d1        <= 1'b0;
            vsync_d2        <= 1'b0;
            vsync_d3        <= 1'b0;

            acc_r           <= 36'd0;
            acc_g           <= 36'd0;
            acc_b           <= 36'd0;
            acc_cnt         <= 24'd0;
            lat_r           <= 36'd0;
            lat_g           <= 36'd0;
            lat_b           <= 36'd0;

            stat_sum_r      <= 32'd0;
            stat_sum_g      <= 32'd0;
            stat_sum_b      <= 32'd0;
            stat_pix_cnt    <= 24'd0;

            gain_r          <= GAIN_ONE;
            gain_g          <= GAIN_ONE;
            gain_b          <= GAIN_ONE;
            gains_valid     <= 1'b0;

            state           <= S_IDLE;
            ch              <= 2'd0;
            bit_idx         <= 4'd0;
            total_reg       <= 38'd0;
            denom_reg       <= 38'd0;
            sum_c_zero      <= 1'b0;
            total_zero      <= 1'b0;
            cmp_max         <= 1'b0;
            cmp_min         <= 1'b0;
            rem             <= 39'd0;
            d_reg           <= 39'd0;
            quot            <= 13'd0;
            raw_gain_reg    <= GAIN_ONE;
        end else begin
            // Filter Stage 1: capture pixel & min/max
            pix_r_d1        <= r_in;
            pix_g_d1        <= g_in;
            pix_b_d1        <= b_in;
            valid_d1        <= valid_in;
            max_rgb_d1      <= max_rgb_s0;
            min_rgb_d1      <= min_rgb_s0;

            // Filter Stage 2: evaluate chroma & bounds (aligned with vsync_d2)
            pix_r_d2        <= pix_r_d1;
            pix_g_d2        <= pix_g_d1;
            pix_b_d2        <= pix_b_d1;
            pix_ok_valid_d2 <= valid_d1 && pix_ok_s1;
            vsync_d1        <= vsync_in;
            vsync_d2        <= vsync_d1;
            vsync_d3        <= vsync_d2;

            gains_valid     <= 1'b0;

            // Stage 3: Frame Accumulation & vsync Latch
            if (vsync_rising) begin
                lat_r        <= acc_r;
                lat_g        <= acc_g;
                lat_b        <= acc_b;
                stat_sum_r   <= acc_r[35:4];
                stat_sum_g   <= acc_g[35:4];
                stat_sum_b   <= acc_b[35:4];
                stat_pix_cnt <= acc_cnt;

                acc_r        <= 36'd0;
                acc_g        <= 36'd0;
                acc_b        <= 36'd0;
                acc_cnt      <= 24'd0;

                if (acc_cnt != 24'd0) begin
                    ch    <= 2'd0;
                    state <= S_SUM;
                end else begin
                    state <= S_DONE;
                end
            end else if (pix_ok_valid_d2) begin
                acc_r   <= acc_r + {24'd0, pix_r_d2};
                acc_g   <= acc_g + {24'd0, pix_g_d2};
                acc_b   <= acc_b + {24'd0, pix_b_d2};
                acc_cnt <= acc_cnt + 24'd1;
            end

            // Pipelined 0-DSP Restoring Divider + IIR FSM
            case (state)
                S_IDLE: begin
                    // Wait for vsync_rising
                end

                S_SUM: begin
                    total_reg <= {2'b00, lat_r} + {2'b00, lat_g} + {2'b00, lat_b};
                    state     <= S_MUX;
                end

                S_MUX: begin
                    denom_reg  <= {1'b0, sum_c, 1'b0} + {2'b00, sum_c}; // 3 * sum_c
                    sum_c_zero <= (sum_c == 36'd0);
                    state      <= S_CMP;
                end

                S_CMP: begin
                    total_zero <= (total_reg == 38'd0);
                    cmp_max    <= ({1'b0, total_reg} >= {denom_reg, 1'b0});
                    cmp_min    <= ({total_reg, 1'b0} <= {1'b0, denom_reg});
                    rem        <= {1'b0, total_reg};
                    d_reg      <= {1'b0, denom_reg};
                    quot       <= 13'd0;
                    bit_idx    <= 4'd12;
                    state      <= S_PREP;
                end

                S_PREP: begin
                    if (sum_c_zero || total_zero) begin
                        raw_gain_reg <= GAIN_ONE;
                        state        <= S_IIR;
                    end else if (cmp_max) begin
                        raw_gain_reg <= GAIN_MAX;
                        state        <= S_IIR;
                    end else if (cmp_min) begin
                        raw_gain_reg <= GAIN_MIN;
                        state        <= S_IIR;
                    end else begin
                        state        <= S_DIV;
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
                    raw_gain_reg <= $signed({3'b000, quot});
                    state        <= S_IIR;
                end

                S_IIR: begin
                    write_ch_gain_iir(ch, raw_gain_reg);
                    if (ch == 2'd2)
                        state <= S_DONE;
                    else begin
                        ch    <= ch + 2'd1;
                        state <= S_MUX;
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
