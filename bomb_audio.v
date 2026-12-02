// ============================================================================
// bomb_audio.v - sound for Bomb Rush through the DE1-SoC audio-out jack.
//
// Turns game events into one-clock pulses for bomb_sounds (the synthesizer) and sends the
// samples it makes to the codec through the course Audio_Controller. avconf sets up the
// WM8731 codec over I2C (48 kHz).
//
//   sec_tick    1 clock pulse every timer count   -> bomb "tick"
//   games_done  goes up by 1 when a minigame is beaten -> 2 s "correct answer" chime
//   win / lose  levels from the main FSM; the rising edge -> win jingle / explosion
//
// Whenever the audio FIFO has room (audio_out_allowed) one new sample is written and the
// synthesizer advances one sample (ce), so all timing is in samples (48000 = 1 second).
// ============================================================================
module bomb_audio (clock, resetn, sec_tick, games_done, win, lose,
                   AUD_ADCDAT, AUD_BCLK, AUD_ADCLRCK, AUD_DACLRCK, AUD_XCK, AUD_DACDAT,
                   FPGA_I2C_SCLK, FPGA_I2C_SDAT);
    input        clock, resetn;
    input        sec_tick;
    input  [2:0] games_done;
    input        win, lose;
    input        AUD_ADCDAT;
    inout        AUD_BCLK, AUD_ADCLRCK, AUD_DACLRCK;
    output       AUD_XCK, AUD_DACDAT;
    output       FPGA_I2C_SCLK;
    inout        FPGA_I2C_SDAT;

    // ---------------- events ----------------
    reg [2:0] games_prev;
    reg       win_prev, lose_prev;
    always @(posedge clock) begin
        if (!resetn) begin
            games_prev <= 3'd0;
            win_prev   <= 1'b0;
            lose_prev  <= 1'b0;
        end else begin
            games_prev <= games_done;
            win_prev   <= win;
            lose_prev  <= lose;
        end
    end
    wire solved_p = (games_done > games_prev);
    wire win_p    = win  & ~win_prev;
    wire lose_p   = lose & ~lose_prev;

    // ---------------- synthesizer ----------------
    wire               ce;
    wire signed [15:0] sample;
    bomb_sounds SND (.clock(clock), .resetn(resetn), .ce(ce),
                     .tick_p(sec_tick), .solved_p(solved_p), .win_p(win_p), .lose_p(lose_p),
                     .sample(sample));

    // ---------------- codec ----------------
    Audio_Controller AC (.CLOCK_50(clock), .reset(~resetn),
                         .clear_audio_in_memory(1'b0), .read_audio_in(1'b0),
                         .clear_audio_out_memory(1'b0),
                         .left_channel_audio_out({sample, 16'd0}),
                         .right_channel_audio_out({sample, 16'd0}),
                         .write_audio_out(ce),
                         .AUD_ADCDAT(AUD_ADCDAT), .AUD_BCLK(AUD_BCLK),
                         .AUD_ADCLRCK(AUD_ADCLRCK), .AUD_DACLRCK(AUD_DACLRCK),
                         .left_channel_audio_in(), .right_channel_audio_in(),
                         .audio_in_available(),
                         .audio_out_allowed(ce),
                         .AUD_XCK(AUD_XCK), .AUD_DACDAT(AUD_DACDAT));

    avconf #(.USE_MIC_INPUT(1'b1)) CODEC_CFG (.CLOCK_50(clock), .reset(~resetn),
                                              .FPGA_I2C_SCLK(FPGA_I2C_SCLK),
                                              .FPGA_I2C_SDAT(FPGA_I2C_SDAT));
endmodule
