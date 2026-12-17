`timescale 1ns / 1ps

// =============================================================================
// Module: lut_srgb_degamma
// Description:
//   IEC 61966-2-1 sRGB 8-bit -> Linear 8-bit Degamma LUT (gamma ~ 2.2).
//   Uses three 256x8-bit synchronous ROMs (inferred as M10K BRAM on Cyclone V).
//   Pipeline Latency: 1 clock cycle (identical whether enable is 0 or 1).
// =============================================================================
module lut_srgb_degamma (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       enable,

    input  wire       valid_in,
    input  wire       hsync_in,
    input  wire       vsync_in,
    input  wire [7:0] r_in,
    input  wire [7:0] g_in,
    input  wire [7:0] b_in,

    output reg        valid_out,
    output reg        hsync_out,
    output reg        vsync_out,
    output wire [7:0] r_out,
    output wire [7:0] g_out,
    output wire [7:0] b_out
);

    (* romstyle = "M10K" *) reg [7:0] lut_r [0:255];
    (* romstyle = "M10K" *) reg [7:0] lut_g [0:255];
    (* romstyle = "M10K" *) reg [7:0] lut_b [0:255];

    initial begin
        lut_r[  0] = 8'd  0; lut_g[  0] = 8'd  0; lut_b[  0] = 8'd  0;
        lut_r[  1] = 8'd  0; lut_g[  1] = 8'd  0; lut_b[  1] = 8'd  0;
        lut_r[  2] = 8'd  0; lut_g[  2] = 8'd  0; lut_b[  2] = 8'd  0;
        lut_r[  3] = 8'd  0; lut_g[  3] = 8'd  0; lut_b[  3] = 8'd  0;
        lut_r[  4] = 8'd  0; lut_g[  4] = 8'd  0; lut_b[  4] = 8'd  0;
        lut_r[  5] = 8'd  0; lut_g[  5] = 8'd  0; lut_b[  5] = 8'd  0;
        lut_r[  6] = 8'd  0; lut_g[  6] = 8'd  0; lut_b[  6] = 8'd  0;
        lut_r[  7] = 8'd  1; lut_g[  7] = 8'd  1; lut_b[  7] = 8'd  1;
        lut_r[  8] = 8'd  1; lut_g[  8] = 8'd  1; lut_b[  8] = 8'd  1;
        lut_r[  9] = 8'd  1; lut_g[  9] = 8'd  1; lut_b[  9] = 8'd  1;
        lut_r[ 10] = 8'd  1; lut_g[ 10] = 8'd  1; lut_b[ 10] = 8'd  1;
        lut_r[ 11] = 8'd  1; lut_g[ 11] = 8'd  1; lut_b[ 11] = 8'd  1;
        lut_r[ 12] = 8'd  1; lut_g[ 12] = 8'd  1; lut_b[ 12] = 8'd  1;
        lut_r[ 13] = 8'd  1; lut_g[ 13] = 8'd  1; lut_b[ 13] = 8'd  1;
        lut_r[ 14] = 8'd  1; lut_g[ 14] = 8'd  1; lut_b[ 14] = 8'd  1;
        lut_r[ 15] = 8'd  1; lut_g[ 15] = 8'd  1; lut_b[ 15] = 8'd  1;
        lut_r[ 16] = 8'd  1; lut_g[ 16] = 8'd  1; lut_b[ 16] = 8'd  1;
        lut_r[ 17] = 8'd  1; lut_g[ 17] = 8'd  1; lut_b[ 17] = 8'd  1;
        lut_r[ 18] = 8'd  2; lut_g[ 18] = 8'd  2; lut_b[ 18] = 8'd  2;
        lut_r[ 19] = 8'd  2; lut_g[ 19] = 8'd  2; lut_b[ 19] = 8'd  2;
        lut_r[ 20] = 8'd  2; lut_g[ 20] = 8'd  2; lut_b[ 20] = 8'd  2;
        lut_r[ 21] = 8'd  2; lut_g[ 21] = 8'd  2; lut_b[ 21] = 8'd  2;
        lut_r[ 22] = 8'd  2; lut_g[ 22] = 8'd  2; lut_b[ 22] = 8'd  2;
        lut_r[ 23] = 8'd  2; lut_g[ 23] = 8'd  2; lut_b[ 23] = 8'd  2;
        lut_r[ 24] = 8'd  2; lut_g[ 24] = 8'd  2; lut_b[ 24] = 8'd  2;
        lut_r[ 25] = 8'd  2; lut_g[ 25] = 8'd  2; lut_b[ 25] = 8'd  2;
        lut_r[ 26] = 8'd  3; lut_g[ 26] = 8'd  3; lut_b[ 26] = 8'd  3;
        lut_r[ 27] = 8'd  3; lut_g[ 27] = 8'd  3; lut_b[ 27] = 8'd  3;
        lut_r[ 28] = 8'd  3; lut_g[ 28] = 8'd  3; lut_b[ 28] = 8'd  3;
        lut_r[ 29] = 8'd  3; lut_g[ 29] = 8'd  3; lut_b[ 29] = 8'd  3;
        lut_r[ 30] = 8'd  3; lut_g[ 30] = 8'd  3; lut_b[ 30] = 8'd  3;
        lut_r[ 31] = 8'd  3; lut_g[ 31] = 8'd  3; lut_b[ 31] = 8'd  3;
        lut_r[ 32] = 8'd  4; lut_g[ 32] = 8'd  4; lut_b[ 32] = 8'd  4;
        lut_r[ 33] = 8'd  4; lut_g[ 33] = 8'd  4; lut_b[ 33] = 8'd  4;
        lut_r[ 34] = 8'd  4; lut_g[ 34] = 8'd  4; lut_b[ 34] = 8'd  4;
        lut_r[ 35] = 8'd  4; lut_g[ 35] = 8'd  4; lut_b[ 35] = 8'd  4;
        lut_r[ 36] = 8'd  4; lut_g[ 36] = 8'd  4; lut_b[ 36] = 8'd  4;
        lut_r[ 37] = 8'd  5; lut_g[ 37] = 8'd  5; lut_b[ 37] = 8'd  5;
        lut_r[ 38] = 8'd  5; lut_g[ 38] = 8'd  5; lut_b[ 38] = 8'd  5;
        lut_r[ 39] = 8'd  5; lut_g[ 39] = 8'd  5; lut_b[ 39] = 8'd  5;
        lut_r[ 40] = 8'd  5; lut_g[ 40] = 8'd  5; lut_b[ 40] = 8'd  5;
        lut_r[ 41] = 8'd  6; lut_g[ 41] = 8'd  6; lut_b[ 41] = 8'd  6;
        lut_r[ 42] = 8'd  6; lut_g[ 42] = 8'd  6; lut_b[ 42] = 8'd  6;
        lut_r[ 43] = 8'd  6; lut_g[ 43] = 8'd  6; lut_b[ 43] = 8'd  6;
        lut_r[ 44] = 8'd  6; lut_g[ 44] = 8'd  6; lut_b[ 44] = 8'd  6;
        lut_r[ 45] = 8'd  7; lut_g[ 45] = 8'd  7; lut_b[ 45] = 8'd  7;
        lut_r[ 46] = 8'd  7; lut_g[ 46] = 8'd  7; lut_b[ 46] = 8'd  7;
        lut_r[ 47] = 8'd  7; lut_g[ 47] = 8'd  7; lut_b[ 47] = 8'd  7;
        lut_r[ 48] = 8'd  8; lut_g[ 48] = 8'd  8; lut_b[ 48] = 8'd  8;
        lut_r[ 49] = 8'd  8; lut_g[ 49] = 8'd  8; lut_b[ 49] = 8'd  8;
        lut_r[ 50] = 8'd  8; lut_g[ 50] = 8'd  8; lut_b[ 50] = 8'd  8;
        lut_r[ 51] = 8'd  8; lut_g[ 51] = 8'd  8; lut_b[ 51] = 8'd  8;
        lut_r[ 52] = 8'd  9; lut_g[ 52] = 8'd  9; lut_b[ 52] = 8'd  9;
        lut_r[ 53] = 8'd  9; lut_g[ 53] = 8'd  9; lut_b[ 53] = 8'd  9;
        lut_r[ 54] = 8'd  9; lut_g[ 54] = 8'd  9; lut_b[ 54] = 8'd  9;
        lut_r[ 55] = 8'd 10; lut_g[ 55] = 8'd 10; lut_b[ 55] = 8'd 10;
        lut_r[ 56] = 8'd 10; lut_g[ 56] = 8'd 10; lut_b[ 56] = 8'd 10;
        lut_r[ 57] = 8'd 10; lut_g[ 57] = 8'd 10; lut_b[ 57] = 8'd 10;
        lut_r[ 58] = 8'd 11; lut_g[ 58] = 8'd 11; lut_b[ 58] = 8'd 11;
        lut_r[ 59] = 8'd 11; lut_g[ 59] = 8'd 11; lut_b[ 59] = 8'd 11;
        lut_r[ 60] = 8'd 12; lut_g[ 60] = 8'd 12; lut_b[ 60] = 8'd 12;
        lut_r[ 61] = 8'd 12; lut_g[ 61] = 8'd 12; lut_b[ 61] = 8'd 12;
        lut_r[ 62] = 8'd 12; lut_g[ 62] = 8'd 12; lut_b[ 62] = 8'd 12;
        lut_r[ 63] = 8'd 13; lut_g[ 63] = 8'd 13; lut_b[ 63] = 8'd 13;
        lut_r[ 64] = 8'd 13; lut_g[ 64] = 8'd 13; lut_b[ 64] = 8'd 13;
        lut_r[ 65] = 8'd 13; lut_g[ 65] = 8'd 13; lut_b[ 65] = 8'd 13;
        lut_r[ 66] = 8'd 14; lut_g[ 66] = 8'd 14; lut_b[ 66] = 8'd 14;
        lut_r[ 67] = 8'd 14; lut_g[ 67] = 8'd 14; lut_b[ 67] = 8'd 14;
        lut_r[ 68] = 8'd 15; lut_g[ 68] = 8'd 15; lut_b[ 68] = 8'd 15;
        lut_r[ 69] = 8'd 15; lut_g[ 69] = 8'd 15; lut_b[ 69] = 8'd 15;
        lut_r[ 70] = 8'd 16; lut_g[ 70] = 8'd 16; lut_b[ 70] = 8'd 16;
        lut_r[ 71] = 8'd 16; lut_g[ 71] = 8'd 16; lut_b[ 71] = 8'd 16;
        lut_r[ 72] = 8'd 17; lut_g[ 72] = 8'd 17; lut_b[ 72] = 8'd 17;
        lut_r[ 73] = 8'd 17; lut_g[ 73] = 8'd 17; lut_b[ 73] = 8'd 17;
        lut_r[ 74] = 8'd 17; lut_g[ 74] = 8'd 17; lut_b[ 74] = 8'd 17;
        lut_r[ 75] = 8'd 18; lut_g[ 75] = 8'd 18; lut_b[ 75] = 8'd 18;
        lut_r[ 76] = 8'd 18; lut_g[ 76] = 8'd 18; lut_b[ 76] = 8'd 18;
        lut_r[ 77] = 8'd 19; lut_g[ 77] = 8'd 19; lut_b[ 77] = 8'd 19;
        lut_r[ 78] = 8'd 19; lut_g[ 78] = 8'd 19; lut_b[ 78] = 8'd 19;
        lut_r[ 79] = 8'd 20; lut_g[ 79] = 8'd 20; lut_b[ 79] = 8'd 20;
        lut_r[ 80] = 8'd 20; lut_g[ 80] = 8'd 20; lut_b[ 80] = 8'd 20;
        lut_r[ 81] = 8'd 21; lut_g[ 81] = 8'd 21; lut_b[ 81] = 8'd 21;
        lut_r[ 82] = 8'd 22; lut_g[ 82] = 8'd 22; lut_b[ 82] = 8'd 22;
        lut_r[ 83] = 8'd 22; lut_g[ 83] = 8'd 22; lut_b[ 83] = 8'd 22;
        lut_r[ 84] = 8'd 23; lut_g[ 84] = 8'd 23; lut_b[ 84] = 8'd 23;
        lut_r[ 85] = 8'd 23; lut_g[ 85] = 8'd 23; lut_b[ 85] = 8'd 23;
        lut_r[ 86] = 8'd 24; lut_g[ 86] = 8'd 24; lut_b[ 86] = 8'd 24;
        lut_r[ 87] = 8'd 24; lut_g[ 87] = 8'd 24; lut_b[ 87] = 8'd 24;
        lut_r[ 88] = 8'd 25; lut_g[ 88] = 8'd 25; lut_b[ 88] = 8'd 25;
        lut_r[ 89] = 8'd 25; lut_g[ 89] = 8'd 25; lut_b[ 89] = 8'd 25;
        lut_r[ 90] = 8'd 26; lut_g[ 90] = 8'd 26; lut_b[ 90] = 8'd 26;
        lut_r[ 91] = 8'd 27; lut_g[ 91] = 8'd 27; lut_b[ 91] = 8'd 27;
        lut_r[ 92] = 8'd 27; lut_g[ 92] = 8'd 27; lut_b[ 92] = 8'd 27;
        lut_r[ 93] = 8'd 28; lut_g[ 93] = 8'd 28; lut_b[ 93] = 8'd 28;
        lut_r[ 94] = 8'd 29; lut_g[ 94] = 8'd 29; lut_b[ 94] = 8'd 29;
        lut_r[ 95] = 8'd 29; lut_g[ 95] = 8'd 29; lut_b[ 95] = 8'd 29;
        lut_r[ 96] = 8'd 30; lut_g[ 96] = 8'd 30; lut_b[ 96] = 8'd 30;
        lut_r[ 97] = 8'd 30; lut_g[ 97] = 8'd 30; lut_b[ 97] = 8'd 30;
        lut_r[ 98] = 8'd 31; lut_g[ 98] = 8'd 31; lut_b[ 98] = 8'd 31;
        lut_r[ 99] = 8'd 32; lut_g[ 99] = 8'd 32; lut_b[ 99] = 8'd 32;
        lut_r[100] = 8'd 32; lut_g[100] = 8'd 32; lut_b[100] = 8'd 32;
        lut_r[101] = 8'd 33; lut_g[101] = 8'd 33; lut_b[101] = 8'd 33;
        lut_r[102] = 8'd 34; lut_g[102] = 8'd 34; lut_b[102] = 8'd 34;
        lut_r[103] = 8'd 35; lut_g[103] = 8'd 35; lut_b[103] = 8'd 35;
        lut_r[104] = 8'd 35; lut_g[104] = 8'd 35; lut_b[104] = 8'd 35;
        lut_r[105] = 8'd 36; lut_g[105] = 8'd 36; lut_b[105] = 8'd 36;
        lut_r[106] = 8'd 37; lut_g[106] = 8'd 37; lut_b[106] = 8'd 37;
        lut_r[107] = 8'd 37; lut_g[107] = 8'd 37; lut_b[107] = 8'd 37;
        lut_r[108] = 8'd 38; lut_g[108] = 8'd 38; lut_b[108] = 8'd 38;
        lut_r[109] = 8'd 39; lut_g[109] = 8'd 39; lut_b[109] = 8'd 39;
        lut_r[110] = 8'd 40; lut_g[110] = 8'd 40; lut_b[110] = 8'd 40;
        lut_r[111] = 8'd 41; lut_g[111] = 8'd 41; lut_b[111] = 8'd 41;
        lut_r[112] = 8'd 41; lut_g[112] = 8'd 41; lut_b[112] = 8'd 41;
        lut_r[113] = 8'd 42; lut_g[113] = 8'd 42; lut_b[113] = 8'd 42;
        lut_r[114] = 8'd 43; lut_g[114] = 8'd 43; lut_b[114] = 8'd 43;
        lut_r[115] = 8'd 44; lut_g[115] = 8'd 44; lut_b[115] = 8'd 44;
        lut_r[116] = 8'd 45; lut_g[116] = 8'd 45; lut_b[116] = 8'd 45;
        lut_r[117] = 8'd 45; lut_g[117] = 8'd 45; lut_b[117] = 8'd 45;
        lut_r[118] = 8'd 46; lut_g[118] = 8'd 46; lut_b[118] = 8'd 46;
        lut_r[119] = 8'd 47; lut_g[119] = 8'd 47; lut_b[119] = 8'd 47;
        lut_r[120] = 8'd 48; lut_g[120] = 8'd 48; lut_b[120] = 8'd 48;
        lut_r[121] = 8'd 49; lut_g[121] = 8'd 49; lut_b[121] = 8'd 49;
        lut_r[122] = 8'd 50; lut_g[122] = 8'd 50; lut_b[122] = 8'd 50;
        lut_r[123] = 8'd 51; lut_g[123] = 8'd 51; lut_b[123] = 8'd 51;
        lut_r[124] = 8'd 51; lut_g[124] = 8'd 51; lut_b[124] = 8'd 51;
        lut_r[125] = 8'd 52; lut_g[125] = 8'd 52; lut_b[125] = 8'd 52;
        lut_r[126] = 8'd 53; lut_g[126] = 8'd 53; lut_b[126] = 8'd 53;
        lut_r[127] = 8'd 54; lut_g[127] = 8'd 54; lut_b[127] = 8'd 54;
        lut_r[128] = 8'd 55; lut_g[128] = 8'd 55; lut_b[128] = 8'd 55;
        lut_r[129] = 8'd 56; lut_g[129] = 8'd 56; lut_b[129] = 8'd 56;
        lut_r[130] = 8'd 57; lut_g[130] = 8'd 57; lut_b[130] = 8'd 57;
        lut_r[131] = 8'd 58; lut_g[131] = 8'd 58; lut_b[131] = 8'd 58;
        lut_r[132] = 8'd 59; lut_g[132] = 8'd 59; lut_b[132] = 8'd 59;
        lut_r[133] = 8'd 60; lut_g[133] = 8'd 60; lut_b[133] = 8'd 60;
        lut_r[134] = 8'd 61; lut_g[134] = 8'd 61; lut_b[134] = 8'd 61;
        lut_r[135] = 8'd 62; lut_g[135] = 8'd 62; lut_b[135] = 8'd 62;
        lut_r[136] = 8'd 63; lut_g[136] = 8'd 63; lut_b[136] = 8'd 63;
        lut_r[137] = 8'd 64; lut_g[137] = 8'd 64; lut_b[137] = 8'd 64;
        lut_r[138] = 8'd 65; lut_g[138] = 8'd 65; lut_b[138] = 8'd 65;
        lut_r[139] = 8'd 66; lut_g[139] = 8'd 66; lut_b[139] = 8'd 66;
        lut_r[140] = 8'd 67; lut_g[140] = 8'd 67; lut_b[140] = 8'd 67;
        lut_r[141] = 8'd 68; lut_g[141] = 8'd 68; lut_b[141] = 8'd 68;
        lut_r[142] = 8'd 69; lut_g[142] = 8'd 69; lut_b[142] = 8'd 69;
        lut_r[143] = 8'd 70; lut_g[143] = 8'd 70; lut_b[143] = 8'd 70;
        lut_r[144] = 8'd 71; lut_g[144] = 8'd 71; lut_b[144] = 8'd 71;
        lut_r[145] = 8'd 72; lut_g[145] = 8'd 72; lut_b[145] = 8'd 72;
        lut_r[146] = 8'd 73; lut_g[146] = 8'd 73; lut_b[146] = 8'd 73;
        lut_r[147] = 8'd 74; lut_g[147] = 8'd 74; lut_b[147] = 8'd 74;
        lut_r[148] = 8'd 76; lut_g[148] = 8'd 76; lut_b[148] = 8'd 76;
        lut_r[149] = 8'd 77; lut_g[149] = 8'd 77; lut_b[149] = 8'd 77;
        lut_r[150] = 8'd 78; lut_g[150] = 8'd 78; lut_b[150] = 8'd 78;
        lut_r[151] = 8'd 79; lut_g[151] = 8'd 79; lut_b[151] = 8'd 79;
        lut_r[152] = 8'd 80; lut_g[152] = 8'd 80; lut_b[152] = 8'd 80;
        lut_r[153] = 8'd 81; lut_g[153] = 8'd 81; lut_b[153] = 8'd 81;
        lut_r[154] = 8'd 82; lut_g[154] = 8'd 82; lut_b[154] = 8'd 82;
        lut_r[155] = 8'd 84; lut_g[155] = 8'd 84; lut_b[155] = 8'd 84;
        lut_r[156] = 8'd 85; lut_g[156] = 8'd 85; lut_b[156] = 8'd 85;
        lut_r[157] = 8'd 86; lut_g[157] = 8'd 86; lut_b[157] = 8'd 86;
        lut_r[158] = 8'd 87; lut_g[158] = 8'd 87; lut_b[158] = 8'd 87;
        lut_r[159] = 8'd 88; lut_g[159] = 8'd 88; lut_b[159] = 8'd 88;
        lut_r[160] = 8'd 90; lut_g[160] = 8'd 90; lut_b[160] = 8'd 90;
        lut_r[161] = 8'd 91; lut_g[161] = 8'd 91; lut_b[161] = 8'd 91;
        lut_r[162] = 8'd 92; lut_g[162] = 8'd 92; lut_b[162] = 8'd 92;
        lut_r[163] = 8'd 93; lut_g[163] = 8'd 93; lut_b[163] = 8'd 93;
        lut_r[164] = 8'd 95; lut_g[164] = 8'd 95; lut_b[164] = 8'd 95;
        lut_r[165] = 8'd 96; lut_g[165] = 8'd 96; lut_b[165] = 8'd 96;
        lut_r[166] = 8'd 97; lut_g[166] = 8'd 97; lut_b[166] = 8'd 97;
        lut_r[167] = 8'd 99; lut_g[167] = 8'd 99; lut_b[167] = 8'd 99;
        lut_r[168] = 8'd100; lut_g[168] = 8'd100; lut_b[168] = 8'd100;
        lut_r[169] = 8'd101; lut_g[169] = 8'd101; lut_b[169] = 8'd101;
        lut_r[170] = 8'd103; lut_g[170] = 8'd103; lut_b[170] = 8'd103;
        lut_r[171] = 8'd104; lut_g[171] = 8'd104; lut_b[171] = 8'd104;
        lut_r[172] = 8'd105; lut_g[172] = 8'd105; lut_b[172] = 8'd105;
        lut_r[173] = 8'd107; lut_g[173] = 8'd107; lut_b[173] = 8'd107;
        lut_r[174] = 8'd108; lut_g[174] = 8'd108; lut_b[174] = 8'd108;
        lut_r[175] = 8'd109; lut_g[175] = 8'd109; lut_b[175] = 8'd109;
        lut_r[176] = 8'd111; lut_g[176] = 8'd111; lut_b[176] = 8'd111;
        lut_r[177] = 8'd112; lut_g[177] = 8'd112; lut_b[177] = 8'd112;
        lut_r[178] = 8'd114; lut_g[178] = 8'd114; lut_b[178] = 8'd114;
        lut_r[179] = 8'd115; lut_g[179] = 8'd115; lut_b[179] = 8'd115;
        lut_r[180] = 8'd116; lut_g[180] = 8'd116; lut_b[180] = 8'd116;
        lut_r[181] = 8'd118; lut_g[181] = 8'd118; lut_b[181] = 8'd118;
        lut_r[182] = 8'd119; lut_g[182] = 8'd119; lut_b[182] = 8'd119;
        lut_r[183] = 8'd121; lut_g[183] = 8'd121; lut_b[183] = 8'd121;
        lut_r[184] = 8'd122; lut_g[184] = 8'd122; lut_b[184] = 8'd122;
        lut_r[185] = 8'd124; lut_g[185] = 8'd124; lut_b[185] = 8'd124;
        lut_r[186] = 8'd125; lut_g[186] = 8'd125; lut_b[186] = 8'd125;
        lut_r[187] = 8'd127; lut_g[187] = 8'd127; lut_b[187] = 8'd127;
        lut_r[188] = 8'd128; lut_g[188] = 8'd128; lut_b[188] = 8'd128;
        lut_r[189] = 8'd130; lut_g[189] = 8'd130; lut_b[189] = 8'd130;
        lut_r[190] = 8'd131; lut_g[190] = 8'd131; lut_b[190] = 8'd131;
        lut_r[191] = 8'd133; lut_g[191] = 8'd133; lut_b[191] = 8'd133;
        lut_r[192] = 8'd134; lut_g[192] = 8'd134; lut_b[192] = 8'd134;
        lut_r[193] = 8'd136; lut_g[193] = 8'd136; lut_b[193] = 8'd136;
        lut_r[194] = 8'd138; lut_g[194] = 8'd138; lut_b[194] = 8'd138;
        lut_r[195] = 8'd139; lut_g[195] = 8'd139; lut_b[195] = 8'd139;
        lut_r[196] = 8'd141; lut_g[196] = 8'd141; lut_b[196] = 8'd141;
        lut_r[197] = 8'd142; lut_g[197] = 8'd142; lut_b[197] = 8'd142;
        lut_r[198] = 8'd144; lut_g[198] = 8'd144; lut_b[198] = 8'd144;
        lut_r[199] = 8'd146; lut_g[199] = 8'd146; lut_b[199] = 8'd146;
        lut_r[200] = 8'd147; lut_g[200] = 8'd147; lut_b[200] = 8'd147;
        lut_r[201] = 8'd149; lut_g[201] = 8'd149; lut_b[201] = 8'd149;
        lut_r[202] = 8'd151; lut_g[202] = 8'd151; lut_b[202] = 8'd151;
        lut_r[203] = 8'd152; lut_g[203] = 8'd152; lut_b[203] = 8'd152;
        lut_r[204] = 8'd154; lut_g[204] = 8'd154; lut_b[204] = 8'd154;
        lut_r[205] = 8'd156; lut_g[205] = 8'd156; lut_b[205] = 8'd156;
        lut_r[206] = 8'd157; lut_g[206] = 8'd157; lut_b[206] = 8'd157;
        lut_r[207] = 8'd159; lut_g[207] = 8'd159; lut_b[207] = 8'd159;
        lut_r[208] = 8'd161; lut_g[208] = 8'd161; lut_b[208] = 8'd161;
        lut_r[209] = 8'd163; lut_g[209] = 8'd163; lut_b[209] = 8'd163;
        lut_r[210] = 8'd164; lut_g[210] = 8'd164; lut_b[210] = 8'd164;
        lut_r[211] = 8'd166; lut_g[211] = 8'd166; lut_b[211] = 8'd166;
        lut_r[212] = 8'd168; lut_g[212] = 8'd168; lut_b[212] = 8'd168;
        lut_r[213] = 8'd170; lut_g[213] = 8'd170; lut_b[213] = 8'd170;
        lut_r[214] = 8'd171; lut_g[214] = 8'd171; lut_b[214] = 8'd171;
        lut_r[215] = 8'd173; lut_g[215] = 8'd173; lut_b[215] = 8'd173;
        lut_r[216] = 8'd175; lut_g[216] = 8'd175; lut_b[216] = 8'd175;
        lut_r[217] = 8'd177; lut_g[217] = 8'd177; lut_b[217] = 8'd177;
        lut_r[218] = 8'd179; lut_g[218] = 8'd179; lut_b[218] = 8'd179;
        lut_r[219] = 8'd181; lut_g[219] = 8'd181; lut_b[219] = 8'd181;
        lut_r[220] = 8'd183; lut_g[220] = 8'd183; lut_b[220] = 8'd183;
        lut_r[221] = 8'd184; lut_g[221] = 8'd184; lut_b[221] = 8'd184;
        lut_r[222] = 8'd186; lut_g[222] = 8'd186; lut_b[222] = 8'd186;
        lut_r[223] = 8'd188; lut_g[223] = 8'd188; lut_b[223] = 8'd188;
        lut_r[224] = 8'd190; lut_g[224] = 8'd190; lut_b[224] = 8'd190;
        lut_r[225] = 8'd192; lut_g[225] = 8'd192; lut_b[225] = 8'd192;
        lut_r[226] = 8'd194; lut_g[226] = 8'd194; lut_b[226] = 8'd194;
        lut_r[227] = 8'd196; lut_g[227] = 8'd196; lut_b[227] = 8'd196;
        lut_r[228] = 8'd198; lut_g[228] = 8'd198; lut_b[228] = 8'd198;
        lut_r[229] = 8'd200; lut_g[229] = 8'd200; lut_b[229] = 8'd200;
        lut_r[230] = 8'd202; lut_g[230] = 8'd202; lut_b[230] = 8'd202;
        lut_r[231] = 8'd204; lut_g[231] = 8'd204; lut_b[231] = 8'd204;
        lut_r[232] = 8'd206; lut_g[232] = 8'd206; lut_b[232] = 8'd206;
        lut_r[233] = 8'd208; lut_g[233] = 8'd208; lut_b[233] = 8'd208;
        lut_r[234] = 8'd210; lut_g[234] = 8'd210; lut_b[234] = 8'd210;
        lut_r[235] = 8'd212; lut_g[235] = 8'd212; lut_b[235] = 8'd212;
        lut_r[236] = 8'd214; lut_g[236] = 8'd214; lut_b[236] = 8'd214;
        lut_r[237] = 8'd216; lut_g[237] = 8'd216; lut_b[237] = 8'd216;
        lut_r[238] = 8'd218; lut_g[238] = 8'd218; lut_b[238] = 8'd218;
        lut_r[239] = 8'd220; lut_g[239] = 8'd220; lut_b[239] = 8'd220;
        lut_r[240] = 8'd222; lut_g[240] = 8'd222; lut_b[240] = 8'd222;
        lut_r[241] = 8'd224; lut_g[241] = 8'd224; lut_b[241] = 8'd224;
        lut_r[242] = 8'd226; lut_g[242] = 8'd226; lut_b[242] = 8'd226;
        lut_r[243] = 8'd229; lut_g[243] = 8'd229; lut_b[243] = 8'd229;
        lut_r[244] = 8'd231; lut_g[244] = 8'd231; lut_b[244] = 8'd231;
        lut_r[245] = 8'd233; lut_g[245] = 8'd233; lut_b[245] = 8'd233;
        lut_r[246] = 8'd235; lut_g[246] = 8'd235; lut_b[246] = 8'd235;
        lut_r[247] = 8'd237; lut_g[247] = 8'd237; lut_b[247] = 8'd237;
        lut_r[248] = 8'd239; lut_g[248] = 8'd239; lut_b[248] = 8'd239;
        lut_r[249] = 8'd242; lut_g[249] = 8'd242; lut_b[249] = 8'd242;
        lut_r[250] = 8'd244; lut_g[250] = 8'd244; lut_b[250] = 8'd244;
        lut_r[251] = 8'd246; lut_g[251] = 8'd246; lut_b[251] = 8'd246;
        lut_r[252] = 8'd248; lut_g[252] = 8'd248; lut_b[252] = 8'd248;
        lut_r[253] = 8'd250; lut_g[253] = 8'd250; lut_b[253] = 8'd250;
        lut_r[254] = 8'd253; lut_g[254] = 8'd253; lut_b[254] = 8'd253;
        lut_r[255] = 8'd255; lut_g[255] = 8'd255; lut_b[255] = 8'd255;
    end

    reg [7:0] rom_r, rom_g, rom_b;
    reg [7:0] r_byp, g_byp, b_byp;
    reg       en_d;

    // Pure synchronous ROM read (no async reset) for clean M10K BRAM inference
    always @(posedge clk) begin
        rom_r <= lut_r[r_in];
        rom_g <= lut_g[g_in];
        rom_b <= lut_b[b_in];
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_byp     <= 8'd0;
            g_byp     <= 8'd0;
            b_byp     <= 8'd0;
            en_d      <= 1'b0;
            valid_out <= 1'b0;
            hsync_out <= 1'b0;
            vsync_out <= 1'b0;
        end else begin
            r_byp     <= r_in;
            g_byp     <= g_in;
            b_byp     <= b_in;
            en_d      <= enable;
            valid_out <= valid_in;
            hsync_out <= hsync_in;
            vsync_out <= vsync_in;
        end
    end

    assign r_out = en_d ? rom_r : r_byp;
    assign g_out = en_d ? rom_g : g_byp;
    assign b_out = en_d ? rom_b : b_byp;

endmodule
