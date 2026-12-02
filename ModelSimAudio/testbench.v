`timescale 1ns/1ns
// ModelSim testbench for bomb_sounds (module name "testbench", DUT instance "U1").
//
// It plays every sound once and checks its length and loudness, checks that the important sounds
// replace the less important ones, and checks that the sound is counted in samples (it must sound the
// same if the audio chip takes samples more slowly). It also writes everything it plays to the file
// bomb_sounds.wav (48 kHz, 16 bit, mono) so you can LISTEN to the sounds on your computer.
//
// Here one clock cycle = one audio sample (ce = 1), so a 4-second sound only takes 192,000 clocks.
module testbench;
    reg  clock    = 0;
    reg  resetn   = 0;
    reg  ce       = 1;                // 1 = make a new sample on this clock
    reg  tick_p   = 0, solved_p = 0, win_p = 0, lose_p = 0;
    wire signed [15:0] sample;

    bomb_sounds U1 (clock, resetn, ce, tick_p, solved_p, win_p, lose_p, sample);

    always #10 clock = ~clock;

    // ---------------- record every sample (for the WAV file and for the measurements) ----------------
    localparam NMAX = 600000;         // the first 12.5 seconds are kept for the WAV file
    reg signed [15:0] rec [0:NMAX-1];
    integer n = 0;                    // number of samples made so far

    reg signed [15:0] cmp [0:19999];  // a short recording used by the "slow audio chip" test
    integer cn = 0;
    reg     cmp_on = 0;

    integer seg_start = 0, seg_last = 0, seg_peak = 0;   // measurements of the sound being played now
    localparam THRESH = 100;                              // quieter than this (-50 dB) counts as silence

    always @(negedge clock)
        if (ce && resetn) begin
            if (n < NMAX) rec[n] = sample;
            if (cmp_on && cn < 20000) begin cmp[cn] = sample; cn = cn + 1; end
            if (sample > THRESH || sample < -THRESH) seg_last = n - seg_start;
            if (sample > seg_peak)  seg_peak = sample;
            if (-sample > seg_peak) seg_peak = -sample;
            n = n + 1;
        end

    integer errors = 0;

    task check;
        input cond;
        input [8*60:1] msg;
        begin
            if (!cond) begin errors = errors + 1; $display("FAIL: %0s", msg); end
            else $display("ok:   %0s", msg);
        end
    endtask

    task new_segment; begin seg_start = n; seg_last = 0; seg_peak = 0; end endtask
    task wait_samples; input integer k; begin repeat (k) @(posedge clock); end endtask

    // one-clock pulses
    task do_tick;   begin @(posedge clock); #1 tick_p   = 1; @(posedge clock); #1 tick_p   = 0; end endtask
    task do_solved; begin @(posedge clock); #1 solved_p = 1; @(posedge clock); #1 solved_p = 0; end endtask
    task do_win;    begin @(posedge clock); #1 win_p    = 1; @(posedge clock); #1 win_p    = 0; end endtask
    task do_lose;   begin @(posedge clock); #1 lose_p   = 1; @(posedge clock); #1 lose_p   = 0; end endtask

    function integer ms; input integer samples; begin ms = (samples * 1000) / 48000; end endfunction

    // ---------------- for the ce test ----------------
    reg signed [15:0] ref_a [0:19999];
    integer i, first_a, first_b, bad;

    // ---------------- WAV file ----------------
    integer fd, k, n_wav = 0;
    task wr32; input [31:0] v; begin $fwrite(fd, "%c%c%c%c", v[7:0], v[15:8], v[23:16], v[31:24]); end endtask
    task wr16; input [15:0] v; begin $fwrite(fd, "%c%c", v[7:0], v[15:8]); end endtask

    initial begin
        #100 resetn = 1; wait_samples(100);

        // ---- silence when nothing is playing ----
        new_segment; wait_samples(2000);
        check(seg_peak == 0, "silent when nothing is playing");

        // ---- TICK ----
        new_segment; do_tick; wait_samples(6000);
        $display("      tick: lasts about %0d ms, peak %0d", ms(seg_last), seg_peak);
        check(ms(seg_last) >= 40 && ms(seg_last) <= 90, "tick lasts 40-90 ms");
        check(seg_peak > 3000 && seg_peak < 20000,       "tick is audible but not clipping");
        wait_samples(20000);
        new_segment; do_tick; wait_samples(6000);            // a second tick (restarts cleanly)
        check(seg_peak > 3000, "a second tick plays");
        wait_samples(20000);

        // ---- CHIME (a mini-game was solved) ----
        new_segment; do_solved; wait_samples(110000);
        $display("      chime: lasts about %0d ms, peak %0d", ms(seg_last), seg_peak);
        check(ms(seg_last) >= 1500 && ms(seg_last) <= 2100, "chime lasts about 2 seconds");
        check(seg_peak > 3000 && seg_peak < 20000,           "chime is audible but not clipping");
        wait_samples(10000);

        // ---- WIN ----
        new_segment; do_win; wait_samples(210000);
        $display("      win: lasts about %0d ms, peak %0d", ms(seg_last), seg_peak);
        check(ms(seg_last) >= 3000 && ms(seg_last) <= 4200, "win sound lasts 3-4.2 seconds");
        check(seg_peak > 3000 && seg_peak < 28000,          "win sound is audible but not clipping");
        wait_samples(10000);

        // ---- BOOM (time ran out) ----
        new_segment; do_lose; wait_samples(140000);
        $display("      boom: lasts about %0d ms, peak %0d", ms(seg_last), seg_peak);
        check(ms(seg_last) >= 2000 && ms(seg_last) <= 2800, "explosion lasts about 2-2.7 seconds");
        check(seg_peak > 8000 && seg_peak < 32767,          "explosion is loud but not clipping");
        wait_samples(10000);

        // ---- after every sound has ended, the output is exactly silent again ----
        n_wav = n;                                // (the WAV file ends here)
        new_segment; wait_samples(3000);
        check(seg_peak == 0, "silent again after the sounds");

        // ---- priorities ----
        // win and "game solved" together (solving game 5): only the win sound plays
        new_segment; @(posedge clock); #1 win_p = 1; solved_p = 1; @(posedge clock); #1 win_p = 0; solved_p = 0; wait_samples(210000);
        check(ms(seg_last) >= 3000 && ms(seg_last) <= 4200, "win + solved together: win sound only");
        wait_samples(10000);

        // a tick while the chime plays: both are heard (chime is not cut off)
        new_segment; do_solved; wait_samples(20000); do_tick; wait_samples(100000);
        check(ms(seg_last) >= 1500 && ms(seg_last) <= 2100, "a tick does not cut the chime short");
        wait_samples(10000);

        // lose while the chime plays: the explosion takes over
        new_segment; do_solved; wait_samples(10000); do_lose; wait_samples(140000);
        check(ms(seg_last) >= 2000 && ms(seg_last) <= 2900, "lose during the chime: the explosion plays");
        wait_samples(10000);

        // a tick right before win: the tick is cancelled
        new_segment; do_tick; do_win; wait_samples(210000);
        check(ms(seg_last) >= 3000 && ms(seg_last) <= 4200, "tick + win together: win sound only");
        wait_samples(10000);

        // ---- timing is counted in samples, not clocks: slow audio chip, same sound ----
        resetn = 0; wait_samples(3); resetn = 1; wait_samples(10);
        // reference: the chime with ce = 1 (a new sample on every clock)
        cn = 0; cmp_on = 1; do_solved; wait_samples(20100); cmp_on = 0;
        first_a = -1;
        for (i = 0; i < 20000; i = i + 1) begin
            ref_a[i] = cmp[i];
            if (first_a < 0 && cmp[i] != 0) first_a = i;
        end
        wait_samples(100000); resetn = 0; wait_samples(3); resetn = 1; wait_samples(10);
        // same chime, but the chip only takes a sample on every 3rd clock, and the start pulse comes between samples
        ce = 0; cn = 0; cmp_on = 1;
        @(posedge clock); #1 solved_p = 1; @(posedge clock); #1 solved_p = 0;
        repeat (20100) begin ce = 0; @(posedge clock); #1 ce = 0; @(posedge clock); #1 ce = 1; @(posedge clock); #1; end
        ce = 0; cmp_on = 0;
        first_b = -1; bad = 0;
        for (i = 0; i < 20000; i = i + 1)
            if (first_b < 0 && cmp[i] != 0) first_b = i;
        if (first_a >= 0 && first_b >= 0)
            for (i = 0; i < 19000; i = i + 1)
                if (cmp[first_b + i] !== ref_a[first_a + i]) bad = bad + 1;
        check(first_a >= 0 && first_b >= 0 && bad == 0, "sound is identical when samples come 3x slower");
        ce = 1; wait_samples(10);

        // ---- write the WAV file ----
        fd = $fopen("bomb_sounds.wav", "wb");
        $fwrite(fd, "RIFF"); wr32(36 + 2 * n_wav); $fwrite(fd, "WAVEfmt ");
        wr32(16); wr16(1); wr16(1); wr32(48000); wr32(96000); wr16(2); wr16(16);
        $fwrite(fd, "data"); wr32(2 * n_wav);
        for (k = 0; k < n_wav; k = k + 1) wr16(rec[k]);
        $fclose(fd);
        $display("wrote bomb_sounds.wav (%0d samples = %0d.%0d s): tick, tick, chime, win, boom",
                 n_wav, n_wav / 48000, ((n_wav % 48000) * 10) / 48000);

        if (errors == 0) $display("ALL PASS"); else $display("%0d ERRORS", errors);
`ifdef __ICARUS__
        $finish;
`else
        $stop;
`endif
    end
endmodule
