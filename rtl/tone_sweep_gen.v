//------------------------------------------------------------------------------
// Module: tone_sweep_gen
// Description:
//   256-entry Sine-LUT DDS Test Source operating at Fs = 24,414.06 Hz:
//     - sweep_mode = 0 : 3-Tone Chord (763 Hz Bass + 3,052 Hz Mid + 7,629 Hz Treble)
//     - sweep_mode = 1 : Linear frequency sweep from ~381 Hz to ~9.9 kHz
//------------------------------------------------------------------------------
module tone_sweep_gen #(
    parameter SINE_INIT = "sine_256.hex"
)(
    input  wire               clk,         // 100 MHz system clock
    input  wire               rst_n,       // Active-low synchronous reset
    input  wire               sample_tick, // 24,414 Hz sample enable pulse
    input  wire               sweep_mode,  // 0 = 3-tone test chord, 1 = frequency sweep
    output reg  signed [15:0] sample_out   // Signed 16-bit synthesized audio sample
);

    // 256-word signed Q1.15 sine wave ROM initialized from hex file
    reg signed [15:0] sine_lut [0:255];
    initial begin
        $readmemh(SINE_INIT, sine_lut);
    end

    // 24-bit phase tuning words: f_out = (INC * 24414.0625 Hz) / 2^24
    localparam [23:0] INC_BASS   = 24'd524288;   // 762.9 Hz  (Bass band: 0 - 1.2 kHz)
    localparam [23:0] INC_MID    = 24'd2097152;  // 3051.8 Hz (Mid band: 1.2 - 4.5 kHz)
    localparam [23:0] INC_TREBLE = 24'd5242880;  // 7629.4 Hz (Treble band: 4.5 - 12.2 kHz)

    // Linear chirp sweep parameters (~381 Hz to ~9.9 kHz over ~4 seconds)
    localparam [23:0] SWEEP_MIN  = 24'd262144;   // Start frequency (~381 Hz)
    localparam [23:0] SWEEP_MAX  = 24'd6800000;  // End frequency (~9.9 kHz)
    localparam [23:0] SWEEP_STEP = 24'd68;       // Tuning word increment per sample

    // Phase accumulators for each oscillator
    reg [23:0] ph_bass, ph_mid, ph_treble, ph_sweep, sweep_inc;

    // Top 8 bits of each 24-bit phase accumulator index the 256-entry sine ROM
    wire signed [15:0] s_bass   = sine_lut[ph_bass[23:16]];
    wire signed [15:0] s_mid    = sine_lut[ph_mid[23:16]];
    wire signed [15:0] s_treble = sine_lut[ph_treble[23:16]];
    wire signed [15:0] s_sweep  = sine_lut[ph_sweep[23:16]];

    // Arithmetic right-shift each tone by 2 (divide by 4) before summing to prevent clipping
    wire signed [17:0] chord_sum = ($signed({{2{s_bass[15]}}, s_bass}) >>> 2) +
                                   ($signed({{2{s_mid[15]}}, s_mid}) >>> 2) +
                                   ($signed({{2{s_treble[15]}}, s_treble}) >>> 2);

    always @(posedge clk) begin
        if (!rst_n) begin
            ph_bass    <= 24'd0;
            ph_mid     <= 24'd0;
            ph_treble  <= 24'd0;
            ph_sweep   <= 24'd0;
            sweep_inc  <= SWEEP_MIN;
            sample_out <= 16'sd0;
        end else if (sample_tick) begin
            // Advance all phase accumulators at 24.414 kHz
            ph_bass   <= ph_bass   + INC_BASS;
            ph_mid    <= ph_mid    + INC_MID;
            ph_treble <= ph_treble + INC_TREBLE;
            ph_sweep  <= ph_sweep  + sweep_inc;

            // Ramp sweep frequency upward and wrap back to SWEEP_MIN at ceiling
            if (sweep_inc >= SWEEP_MAX)
                sweep_inc <= SWEEP_MIN;
            else
                sweep_inc <= sweep_inc + SWEEP_STEP;

            // Select between 3-tone composite chord and 0.5x-scaled sweep tone
            sample_out <= sweep_mode ? (s_sweep >>> 1) : chord_sum[15:0];
        end
    end

endmodule
