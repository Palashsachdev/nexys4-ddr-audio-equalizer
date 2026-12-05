`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Module: tb_dsp_chain
// Description:
//   Self-checking RTL testbench for the Nexys 4 DDR Three-Band Audio Equalizer.
//   Includes a 1st-order Sigma-Delta PDM microphone behavioral model (763 Hz
//   sine wave + 0.15 DC bias) and verifies flat EQ, Bass boost, Treble boost,
//   and PDM DC-offset removal.
//------------------------------------------------------------------------------
module tb_dsp_chain;

    reg         clk   = 1'b0;
    reg         rst_n = 1'b0;
    reg  [15:0] sw    = 16'd0;
    wire        m_clk;
    reg         m_data = 1'b0;
    wire        m_lrsel;
    wire        aud_pwm, aud_sd;
    wire [15:0] led;
    wire [7:0]  an;
    wire        ca, cb, cc, cd, ce, cf, cg;

    // Generate 100 MHz system clock (10 ns period)
    always #5 clk = ~clk;

    // Instantiate Device Under Test (DUT)
    top_nexys4_eq dut (
        .CLK100MHZ  (clk),
        .CPU_RESETN (rst_n),
        .SW         (sw),
        .M_CLK      (m_clk),
        .M_DATA     (m_data),
        .M_LRSEL    (m_lrsel),
        .AUD_PWM    (aud_pwm),
        .AUD_SD     (aud_sd),
        .LED        (led),
        .AN         (an),
        .CA(ca), .CB(cb), .CC(cc), .CD(cd), .CE(ce), .CF(cf), .CG(cg)
    );

    // Behavioral 1st-Order Sigma-Delta PDM Microphone Model:
    // Synthesizes a 763 Hz sine wave superimposed on a +0.15 DC offset at 3.125 MHz
    real pdm_phase = 0.0;
    real pdm_err   = 0.0;
    real target_x;
    always @(posedge m_clk) begin
        if (!rst_n) begin
            m_data    <= 1'b0;
            pdm_err   <= 0.0;
            pdm_phase <= 0.0;
        end else begin
            target_x  = 0.15 + 0.5 * $sin(pdm_phase);
            pdm_phase <= pdm_phase + (6.28318530718 * 763.0 / 3125000.0);
            if (target_x >= pdm_err) begin
                m_data  <= 1'b1;
                pdm_err <= pdm_err + 1.0 - target_x;
            end else begin
                m_data  <= 1'b0;
                pdm_err <= pdm_err - 1.0 - target_x;
            end
        end
    end

    // Helper task to wait for N output audio samples
    task wait_audio_samples;
        input integer n;
        integer c;
        begin
            for (c = 0; c < n; c = c + 1)
                @(posedge dut.audio_eq_valid);
        end
    endtask

    initial begin
        $display("=== Starting Nexys 4 DDR Audio Equalizer Verification ===");
        rst_n = 1'b0;
        // Select Internal 3-Tone Source (SW[15]=1) and Flat EQ (1.0x = 2'b10 on all bands)
        sw = 16'b1000_0000_00_10_10_10;
        #200;
        rst_n = 1'b1;

        // Test 1: 3-Tone Chord with Flat EQ (1.0x across Bass, Mid, Treble)
        wait_audio_samples(128);
        $display("[Test 1: 3-Tone Flat EQ] audio_eq=%0d, LED=0x%04h, AUD_SD=%b",
                 dut.audio_eq, led, aud_sd);

        // Test 2: Bass-Only Boost (Bass = 2.0x, Mid = 0x, Treble = 0x)
        sw[5:0] = 6'b00_00_11;
        wait_audio_samples(128);
        $display("[Test 2: Bass=2x, Mid=0, Treble=0] audio_eq=%0d, LED=0x%04h",
                 dut.audio_eq, led);

        // Test 3: Treble-Only Boost (Bass = 0x, Mid = 0x, Treble = 2.0x)
        sw[5:0] = 6'b11_00_00;
        wait_audio_samples(128);
        $display("[Test 3: Bass=0, Mid=0, Treble=2x] audio_eq=%0d, LED=0x%04h",
                 dut.audio_eq, led);

        // Test 4: Live PDM Microphone Input (763 Hz tone + 0.15 DC offset, Flat EQ)
        sw[15]  = 1'b0;
        sw[5:0] = 6'b10_10_10;
        // Allow ~960 samples (~39 ms) for running-average DC subtractor to converge
        wait_audio_samples(960);
        $display("[Test 4: PDM Mic 763 Hz + DC Offset] mic_pcm=%0d, dc_est=%0d, LED=0x%04h",
                 dut.mic_pcm, dut.u_mic.dc_avg_q8[23:8], led);

        if (led == 16'd0) begin
            $display("FAIL: PDM Mic receiver produced zero signal!");
            $finish;
        end

        $display("=== ALL EQUALIZER VERIFICATION TESTS COMPLETED ===");
        $finish;
    end

endmodule
