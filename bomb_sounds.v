// ============================================================================
// bomb_sounds.v - makes all the sounds of Bomb Rush as a stream of 16-bit audio samples.
//
// Nothing is stored in memory: every sound is built from simple waveforms.
//   tick   : a short 1800 Hz square-wave "beep" (85 ms) that fades out. Played on every timer count.
//   chime  : "answer correct" jingle, about 2 seconds: two quick rising notes, then a bell-like
//            note that rings out. Played when a mini-game is solved.
//   win    : victory fanfare, about 4 seconds: a rising run of notes, then a held major chord that fades.
//   boom   : explosion, about 2.7 seconds: a burst of noise that gets duller and quieter, with a low
//            thump underneath. Played when the time runs out.
// If two sounds are asked for at the same time, the more important one wins: boom > win > chime/tick.
//
// How it is timed: the module does not use a clock divider. The audio chip takes one sample 48,000
// times per second, and `ce` is high whenever the chip can take another one (see bomb_audio.v).
// Every time ce is high the sound state moves on by exactly one sample, so all times below are
// counted in samples (48,000 samples = 1 second).
//
//   clock    50 MHz          resetn   active-low reset
//   ce       1 = produce the next sample now
//   tick_p / solved_p / win_p / lose_p   one-clock pulses that start the sounds
//   sample   the audio, signed 16-bit (the same value goes to the left and right speaker)
// ============================================================================
module bomb_sounds (clock, resetn, ce, tick_p, solved_p, win_p, lose_p, sample);
    input  clock, resetn, ce;
    input  tick_p, solved_p, win_p, lose_p;
    output reg signed [15:0] sample;

    parameter VOL_SHIFT = 0;        // 0 = normal volume, 1 = half, 2 = quarter ...

    // ---- note frequencies as phase steps: step = frequency * 65536 / 48000 ----
    localparam [15:0] N_C5 = 16'd714,   // 523 Hz
                      N_E5 = 16'd900,   // 659 Hz
                      N_G5 = 16'd1070,  // 784 Hz
                      N_C6 = 16'd1429,  // 1047 Hz
                      N_E6 = 16'd1800,  // 1319 Hz
                      N_G6 = 16'd2141,  // 1568 Hz
                      N_TICK = 16'd2458;// 1800 Hz

    // ------------------------------------------------------------------------
    // Events wait here until the next sample is made (they are 1-clock pulses, ce is not always high)
    // ------------------------------------------------------------------------
    reg p_tick, p_solved, p_win, p_lose;
    always @(posedge clock) begin
        if (!resetn) begin
            p_tick <= 1'b0;  p_solved <= 1'b0;  p_win <= 1'b0;  p_lose <= 1'b0;
        end else begin
            if (tick_p)        p_tick   <= 1'b1;  else if (ce) p_tick   <= 1'b0;
            if (solved_p)      p_solved <= 1'b1;  else if (ce) p_solved <= 1'b0;
            if (win_p)         p_win    <= 1'b1;  else if (ce) p_win    <= 1'b0;
            if (lose_p)        p_lose   <= 1'b1;  else if (ce) p_lose   <= 1'b0;
        end
    end

    // ------------------------------------------------------------------------
    // TICK: square wave at 1800 Hz, 4080 samples (85 ms), quick fade-in, linear fade-out
    // ------------------------------------------------------------------------
    reg        tk_on;
    reg [11:0] tk_t;           // samples since the tick started
    reg [15:0] tk_ph;          // wave phase
    always @(posedge clock) begin
        if (!resetn) begin
            tk_on <= 1'b0;  tk_t <= 12'd0;  tk_ph <= 16'd0;
        end else if (ce) begin
            if (p_win || p_lose) begin
                tk_on <= 1'b0;                               // the end sounds replace the tick
            end else if (p_tick) begin
                tk_on <= 1'b1;  tk_t <= 12'd0;  tk_ph <= 16'd0;
            end else if (tk_on) begin
                tk_t  <= tk_t + 1'b1;
                tk_ph <= tk_ph + N_TICK;
                if (tk_t == 12'd4079) tk_on <= 1'b0;
            end
        end
    end

    wire [7:0] tk_att = (tk_t < 12'd24) ? (tk_t[7:0] * 8'd10) : 8'd255;     // fade in over 24 samples
    wire [7:0] tk_dec = 8'd255 - tk_t[11:4];                                // fade out
    wire [7:0] tk_env = (tk_att < tk_dec) ? tk_att : tk_dec;
    wire signed [15:0] tk_sq  = tk_ph[15] ? 16'sd8000 : -16'sd8000;
    wire signed [24:0] tk_mul = tk_sq * $signed({1'b0, tk_env});
    wire signed [16:0] tk_out = tk_on ? (tk_mul >>> 8) : 17'sd0;

    // ------------------------------------------------------------------------
    // MUSIC (chime and win): one sequencer, three tone voices A, B, C
    //   mu_mode 0 = off, 1 = chime (98,304 samples = 2.05 s), 2 = win (196,608 samples = 4.10 s)
    //   Time is split into slots of 8192 samples (0.17 s). mu_t[17:13] = slot, mu_t[12:0] = time in slot.
    // ------------------------------------------------------------------------
    reg [1:0]  mu_mode;
    reg [17:0] mu_t;
    always @(posedge clock) begin
        if (!resetn) begin
            mu_mode <= 2'd0;  mu_t <= 18'd0;
        end else if (ce) begin
            if (p_lose) begin
                mu_mode <= 2'd0;
            end else if (p_win) begin
                mu_mode <= 2'd2;  mu_t <= 18'd0;
            end else if (p_solved) begin
                mu_mode <= 2'd1;  mu_t <= 18'd0;
            end else if (mu_mode != 2'd0) begin
                mu_t <= mu_t + 1'b1;
                if (mu_mode == 2'd1 && mu_t == 18'd98303)  mu_mode <= 2'd0;
                if (mu_mode == 2'd2 && mu_t == 18'd196607) mu_mode <= 2'd0;
            end
        end
    end

    wire [4:0]  slot = mu_t[17:13];
    wire [12:0] tn   = mu_t[12:0];                      // time inside the current slot

    // a short note: quick fade-in, fades to zero by the end of its slot
    wire [7:0] n_att = (tn < 13'd64) ? {tn[5:0], 2'b00} : 8'd255;
    wire [7:0] n_dec = 8'd255 - tn[12:5];
    wire [7:0] n_env = (n_att < n_dec) ? n_att : n_dec;

    // the long ring-out of the chime's last note (starts at slot 2) and of the win chord (starts at slot 6)
    wire [17:0] tn2 = mu_t - 18'd16384;                 // time since the chime's long note started
    wire [17:0] tn3 = mu_t - 18'd49152;                 // time since the win chord started
    wire [7:0]  l_att2 = (tn2 < 18'd64) ? {tn2[5:0], 2'b00} : 8'd255;
    wire [7:0]  l_att3 = (tn3 < 18'd64) ? {tn3[5:0], 2'b00} : 8'd255;
    wire [20:0] c_mul  = tn2 * 3;
    wire [7:0]  c_e1   = 8'd255 - c_mul[17:10];         // 255 - tn2 * 3 / 1024
    wire [15:0] c_sq   = c_e1 * c_e1;
    wire [7:0]  c_dec  = c_sq[15:8];                    // squared: rings like a bell
    wire [7:0]  c_env  = (l_att2 < c_dec) ? l_att2 : c_dec;
    wire [20:0] w_mul  = tn3 * 7;
    wire [7:0]  w_dec  = 8'd255 - w_mul[19:12];         // 255 - tn3 * 7 / 4096 (slow fade)
    wire [7:0]  w_env  = (l_att3 < w_dec) ? l_att3 : w_dec;

    reg [15:0] incA, incB, incC;
    reg [7:0]  envA, envB, envC;
    always @(*) begin
        incA = 16'd0;  incB = 16'd0;  incC = 16'd0;
        envA = 8'd0;   envB = 8'd0;   envC = 8'd0;
        if (mu_mode == 2'd1) begin                       // ---- chime: G5, C6, then a long E6 ----
            if (slot < 5'd2) begin
                incA = (slot == 5'd0) ? N_G5 : N_C6;
                envA = n_env;
            end else begin
                incA = N_E6;
                envA = c_env;
            end
        end else if (mu_mode == 2'd2) begin              // ---- win: C E G C G C, then the chord C6 E6 G6 ----
            if (slot < 5'd6) begin
                case (slot)
                    5'd0:    incA = N_C5;
                    5'd1:    incA = N_E5;
                    5'd2:    incA = N_G5;
                    5'd3:    incA = N_C6;
                    5'd4:    incA = N_G5;
                    default: incA = N_C6;
                endcase
                envA = n_env;
            end else begin
                incA = N_C6;  incB = N_E6;  incC = N_G6;
                envA = w_env; envB = w_env; envC = w_env;
            end
        end
    end

    // the phases keep running, so changing note never makes a click
    reg [15:0] phA, phB, phC;
    always @(posedge clock) begin
        if (!resetn) begin
            phA <= 16'd0;  phB <= 16'd0;  phC <= 16'd0;
        end else if (ce) begin
            phA <= phA + incA;
            phB <= phB + incB;
            phC <= phC + incC;
        end
    end

    wire signed [16:0] vA, vB, vC;
    tone_voice VA (phA, envA, vA);
    tone_voice VB (phB, envB, vB);
    tone_voice VC (phC, envC, vC);

    // ------------------------------------------------------------------------
    // BOOM: noise through a low-pass filter that closes over time (bright crack -> dull rumble),
    // times a falling volume, plus a sine thump that sweeps down from 90 Hz to 35 Hz.
    // ex_t counts samples: 131,071 = 2.73 s.
    // ------------------------------------------------------------------------
    reg         ex_on;
    reg [16:0]  ex_t;
    reg [31:0]  rng;                 // xorshift random number generator (white noise)
    reg signed [16:0] lp;            // low-pass filter state
    reg [15:0]  ph_th;               // thump phase

    wire [31:0] r1 = rng ^ (rng << 13);
    wire [31:0] r2 = r1 ^ (r1 >> 17);
    wire [31:0] r3 = r2 ^ (r2 << 5);

    wire signed [15:0] noise = rng[31:16];
    wire [3:0]  lp_k    = 4'd1 + {1'b0, ex_t[16:14]};                   // filter gets slower: 1 .. 8
    wire signed [17:0] lp_diff = {{2{noise[15]}}, noise} - {lp[16], lp};
    wire signed [16:0] lp_next = lp + (lp_diff >>> lp_k);

    always @(posedge clock) begin
        if (!resetn) begin
            rng <= 32'hACE1_2468;  ex_on <= 1'b0;  ex_t <= 17'd0;  lp <= 17'sd0;  ph_th <= 16'd0;
        end else if (ce) begin
            rng <= r3;
            if (p_lose) begin
                ex_on <= 1'b1;  ex_t <= 17'd0;  lp <= 17'sd0;  ph_th <= 16'd0;
            end else if (p_win) begin
                ex_on <= 1'b0;
            end else if (ex_on) begin
                ex_t  <= ex_t + 1'b1;
                lp    <= lp_next;
                ph_th <= ph_th + th_inc;
                if (ex_t == 17'd131071) ex_on <= 1'b0;
            end
        end
    end

    wire [7:0]  ex_e1  = 8'd255 - ex_t[16:9];
    wire [15:0] ex_sq  = ex_e1 * ex_e1;
    wire [7:0]  ex_env = ex_sq[15:8];                                    // squared fade-out
    wire signed [16:0] lp_boost = lp;
    wire signed [26:0] ex_mul = lp_boost * $signed({1'b0, ex_env});
    wire signed [16:0] ex_noise = ex_mul >>> 9;

    wire [7:0]  sweep  = ex_t[16:9];                                     // 0 .. 255 over the whole boom
    wire [15:0] th_inc = (sweep < 8'd75) ? (16'd123 - {8'd0, sweep}) : 16'd48;
    wire signed [15:0] th_sin;
    sine_lut TH (ph_th[15:8], th_sin);
    wire signed [24:0] th_mul = th_sin * $signed({1'b0, ex_e1});
    wire signed [16:0] ex_thump = th_mul >>> 8;

    wire signed [17:0] ex_out = ex_on ? ({ex_noise[16], ex_noise} + {ex_thump[16], ex_thump}) : 18'sd0;

    // ------------------------------------------------------------------------
    // Mix everything, limit to 16 bits, and register the sample
    // ------------------------------------------------------------------------
    wire signed [19:0] mix = tk_out + vA + vB + vC + ex_out;
    wire signed [19:0] mix_vol = mix >>> VOL_SHIFT;

    always @(posedge clock) begin
        if (!resetn) begin
            sample <= 16'sd0;
        end else if (ce) begin
            if (mix_vol > 20'sd32767)       sample <= 16'sd32767;
            else if (mix_vol < -20'sd32767) sample <= -16'sd32767;
            else                            sample <= mix_vol[15:0];
        end
    end
endmodule


// ============================================================================
// One tone: a sine wave plus a quieter wave one octave higher (this makes it sound like a bell
// instead of a plain whistle), multiplied by the volume (env, 0-255).
// ============================================================================
module tone_voice (ph, env, out);
    input  [15:0] ph;               // phase: the top 8 bits pick the point on the sine wave
    input  [7:0]  env;
    output signed [16:0] out;

    wire signed [15:0] s1, s2;
    sine_lut L1 (ph[15:8], s1);     // the note
    sine_lut L2 (ph[14:7], s2);     // one octave higher (the phase runs twice as fast)

    wire signed [17:0] mix = s1 + (s2 >>> 2) + (s2 >>> 3);     // note + 0.375 * octave
    wire signed [27:0] mul = mix * $signed({1'b0, env});
    assign out = mul >>> 8;
endmodule


// ============================================================================
// Sine wave table: 256 points around one full cycle, peak value 5000.
// ============================================================================
module sine_lut (p, s_out);
    input  [7:0] p;
    output reg signed [15:0] s_out;
    reg signed [15:0] s;
    always @(*) begin
        case (p)
            8'd0: s = 16'sd0;
            8'd1: s = 16'sd123;
            8'd2: s = 16'sd245;
            8'd3: s = 16'sd368;
            8'd4: s = 16'sd490;
            8'd5: s = 16'sd612;
            8'd6: s = 16'sd734;
            8'd7: s = 16'sd855;
            8'd8: s = 16'sd975;
            8'd9: s = 16'sd1096;
            8'd10: s = 16'sd1215;
            8'd11: s = 16'sd1334;
            8'd12: s = 16'sd1451;
            8'd13: s = 16'sd1568;
            8'd14: s = 16'sd1684;
            8'd15: s = 16'sd1799;
            8'd16: s = 16'sd1913;
            8'd17: s = 16'sd2026;
            8'd18: s = 16'sd2138;
            8'd19: s = 16'sd2248;
            8'd20: s = 16'sd2357;
            8'd21: s = 16'sd2464;
            8'd22: s = 16'sd2571;
            8'd23: s = 16'sd2675;
            8'd24: s = 16'sd2778;
            8'd25: s = 16'sd2879;
            8'd26: s = 16'sd2978;
            8'd27: s = 16'sd3076;
            8'd28: s = 16'sd3172;
            8'd29: s = 16'sd3266;
            8'd30: s = 16'sd3358;
            8'd31: s = 16'sd3448;
            8'd32: s = 16'sd3536;
            8'd33: s = 16'sd3621;
            8'd34: s = 16'sd3705;
            8'd35: s = 16'sd3786;
            8'd36: s = 16'sd3865;
            8'd37: s = 16'sd3942;
            8'd38: s = 16'sd4016;
            8'd39: s = 16'sd4088;
            8'd40: s = 16'sd4157;
            8'd41: s = 16'sd4224;
            8'd42: s = 16'sd4289;
            8'd43: s = 16'sd4350;
            8'd44: s = 16'sd4410;
            8'd45: s = 16'sd4466;
            8'd46: s = 16'sd4520;
            8'd47: s = 16'sd4571;
            8'd48: s = 16'sd4619;
            8'd49: s = 16'sd4665;
            8'd50: s = 16'sd4708;
            8'd51: s = 16'sd4748;
            8'd52: s = 16'sd4785;
            8'd53: s = 16'sd4819;
            8'd54: s = 16'sd4850;
            8'd55: s = 16'sd4879;
            8'd56: s = 16'sd4904;
            8'd57: s = 16'sd4926;
            8'd58: s = 16'sd4946;
            8'd59: s = 16'sd4962;
            8'd60: s = 16'sd4976;
            8'd61: s = 16'sd4986;
            8'd62: s = 16'sd4994;
            8'd63: s = 16'sd4998;
            8'd64: s = 16'sd5000;
            8'd65: s = 16'sd4998;
            8'd66: s = 16'sd4994;
            8'd67: s = 16'sd4986;
            8'd68: s = 16'sd4976;
            8'd69: s = 16'sd4962;
            8'd70: s = 16'sd4946;
            8'd71: s = 16'sd4926;
            8'd72: s = 16'sd4904;
            8'd73: s = 16'sd4879;
            8'd74: s = 16'sd4850;
            8'd75: s = 16'sd4819;
            8'd76: s = 16'sd4785;
            8'd77: s = 16'sd4748;
            8'd78: s = 16'sd4708;
            8'd79: s = 16'sd4665;
            8'd80: s = 16'sd4619;
            8'd81: s = 16'sd4571;
            8'd82: s = 16'sd4520;
            8'd83: s = 16'sd4466;
            8'd84: s = 16'sd4410;
            8'd85: s = 16'sd4350;
            8'd86: s = 16'sd4289;
            8'd87: s = 16'sd4224;
            8'd88: s = 16'sd4157;
            8'd89: s = 16'sd4088;
            8'd90: s = 16'sd4016;
            8'd91: s = 16'sd3942;
            8'd92: s = 16'sd3865;
            8'd93: s = 16'sd3786;
            8'd94: s = 16'sd3705;
            8'd95: s = 16'sd3621;
            8'd96: s = 16'sd3536;
            8'd97: s = 16'sd3448;
            8'd98: s = 16'sd3358;
            8'd99: s = 16'sd3266;
            8'd100: s = 16'sd3172;
            8'd101: s = 16'sd3076;
            8'd102: s = 16'sd2978;
            8'd103: s = 16'sd2879;
            8'd104: s = 16'sd2778;
            8'd105: s = 16'sd2675;
            8'd106: s = 16'sd2571;
            8'd107: s = 16'sd2464;
            8'd108: s = 16'sd2357;
            8'd109: s = 16'sd2248;
            8'd110: s = 16'sd2138;
            8'd111: s = 16'sd2026;
            8'd112: s = 16'sd1913;
            8'd113: s = 16'sd1799;
            8'd114: s = 16'sd1684;
            8'd115: s = 16'sd1568;
            8'd116: s = 16'sd1451;
            8'd117: s = 16'sd1334;
            8'd118: s = 16'sd1215;
            8'd119: s = 16'sd1096;
            8'd120: s = 16'sd975;
            8'd121: s = 16'sd855;
            8'd122: s = 16'sd734;
            8'd123: s = 16'sd612;
            8'd124: s = 16'sd490;
            8'd125: s = 16'sd368;
            8'd126: s = 16'sd245;
            8'd127: s = 16'sd123;
            8'd128: s = 16'sd0;
            8'd129: s = -16'sd123;
            8'd130: s = -16'sd245;
            8'd131: s = -16'sd368;
            8'd132: s = -16'sd490;
            8'd133: s = -16'sd612;
            8'd134: s = -16'sd734;
            8'd135: s = -16'sd855;
            8'd136: s = -16'sd975;
            8'd137: s = -16'sd1096;
            8'd138: s = -16'sd1215;
            8'd139: s = -16'sd1334;
            8'd140: s = -16'sd1451;
            8'd141: s = -16'sd1568;
            8'd142: s = -16'sd1684;
            8'd143: s = -16'sd1799;
            8'd144: s = -16'sd1913;
            8'd145: s = -16'sd2026;
            8'd146: s = -16'sd2138;
            8'd147: s = -16'sd2248;
            8'd148: s = -16'sd2357;
            8'd149: s = -16'sd2464;
            8'd150: s = -16'sd2571;
            8'd151: s = -16'sd2675;
            8'd152: s = -16'sd2778;
            8'd153: s = -16'sd2879;
            8'd154: s = -16'sd2978;
            8'd155: s = -16'sd3076;
            8'd156: s = -16'sd3172;
            8'd157: s = -16'sd3266;
            8'd158: s = -16'sd3358;
            8'd159: s = -16'sd3448;
            8'd160: s = -16'sd3536;
            8'd161: s = -16'sd3621;
            8'd162: s = -16'sd3705;
            8'd163: s = -16'sd3786;
            8'd164: s = -16'sd3865;
            8'd165: s = -16'sd3942;
            8'd166: s = -16'sd4016;
            8'd167: s = -16'sd4088;
            8'd168: s = -16'sd4157;
            8'd169: s = -16'sd4224;
            8'd170: s = -16'sd4289;
            8'd171: s = -16'sd4350;
            8'd172: s = -16'sd4410;
            8'd173: s = -16'sd4466;
            8'd174: s = -16'sd4520;
            8'd175: s = -16'sd4571;
            8'd176: s = -16'sd4619;
            8'd177: s = -16'sd4665;
            8'd178: s = -16'sd4708;
            8'd179: s = -16'sd4748;
            8'd180: s = -16'sd4785;
            8'd181: s = -16'sd4819;
            8'd182: s = -16'sd4850;
            8'd183: s = -16'sd4879;
            8'd184: s = -16'sd4904;
            8'd185: s = -16'sd4926;
            8'd186: s = -16'sd4946;
            8'd187: s = -16'sd4962;
            8'd188: s = -16'sd4976;
            8'd189: s = -16'sd4986;
            8'd190: s = -16'sd4994;
            8'd191: s = -16'sd4998;
            8'd192: s = -16'sd5000;
            8'd193: s = -16'sd4998;
            8'd194: s = -16'sd4994;
            8'd195: s = -16'sd4986;
            8'd196: s = -16'sd4976;
            8'd197: s = -16'sd4962;
            8'd198: s = -16'sd4946;
            8'd199: s = -16'sd4926;
            8'd200: s = -16'sd4904;
            8'd201: s = -16'sd4879;
            8'd202: s = -16'sd4850;
            8'd203: s = -16'sd4819;
            8'd204: s = -16'sd4785;
            8'd205: s = -16'sd4748;
            8'd206: s = -16'sd4708;
            8'd207: s = -16'sd4665;
            8'd208: s = -16'sd4619;
            8'd209: s = -16'sd4571;
            8'd210: s = -16'sd4520;
            8'd211: s = -16'sd4466;
            8'd212: s = -16'sd4410;
            8'd213: s = -16'sd4350;
            8'd214: s = -16'sd4289;
            8'd215: s = -16'sd4224;
            8'd216: s = -16'sd4157;
            8'd217: s = -16'sd4088;
            8'd218: s = -16'sd4016;
            8'd219: s = -16'sd3942;
            8'd220: s = -16'sd3865;
            8'd221: s = -16'sd3786;
            8'd222: s = -16'sd3705;
            8'd223: s = -16'sd3621;
            8'd224: s = -16'sd3536;
            8'd225: s = -16'sd3448;
            8'd226: s = -16'sd3358;
            8'd227: s = -16'sd3266;
            8'd228: s = -16'sd3172;
            8'd229: s = -16'sd3076;
            8'd230: s = -16'sd2978;
            8'd231: s = -16'sd2879;
            8'd232: s = -16'sd2778;
            8'd233: s = -16'sd2675;
            8'd234: s = -16'sd2571;
            8'd235: s = -16'sd2464;
            8'd236: s = -16'sd2357;
            8'd237: s = -16'sd2248;
            8'd238: s = -16'sd2138;
            8'd239: s = -16'sd2026;
            8'd240: s = -16'sd1913;
            8'd241: s = -16'sd1799;
            8'd242: s = -16'sd1684;
            8'd243: s = -16'sd1568;
            8'd244: s = -16'sd1451;
            8'd245: s = -16'sd1334;
            8'd246: s = -16'sd1215;
            8'd247: s = -16'sd1096;
            8'd248: s = -16'sd975;
            8'd249: s = -16'sd855;
            8'd250: s = -16'sd734;
            8'd251: s = -16'sd612;
            8'd252: s = -16'sd490;
            8'd253: s = -16'sd368;
            8'd254: s = -16'sd245;
            8'd255: s = -16'sd123;
            default: s = 16'sd0;
        endcase
        s_out = s;
    end
endmodule
