//------------------------------------------------------------------------------
// Module: pwm_audio_out
// Description:
//   10-bit PWM Audio DAC for Nexys 4 DDR (AUD_PWM + AUD_SD).
//   Carrier frequency = 100 MHz / 1024 = 97.65625 kHz (~5x above 20 kHz),
//   reconstructed by the on-board Sallen-Key low-pass filter.
//   Uses open-drain signaling (drive 0 or tri-state Z) per board specification.
//------------------------------------------------------------------------------
module pwm_audio_out (
    input  wire               clk,          // 100 MHz system clock
    input  wire               rst_n,        // Active-low synchronous reset
    input  wire signed [15:0] sample_in,    // Equalized signed 16-bit audio sample
    input  wire               sample_valid, // Strobe indicating updated audio sample
    input  wire               mute,         // 1 = mute output (50% duty + AUD_SD=0)
    output wire               aud_pwm,      // Open-drain PWM output pin
    output wire               aud_sd        // Audio amplifier shutdown (active-low)
);

    reg [9:0] pwm_cnt;  // Free-running 10-bit PWM carrier counter (0..1023)
    reg [9:0] duty_reg; // Latched 10-bit duty cycle threshold (512 = digital silence)
    reg       pwm_raw;  // Internal single-ended PWM waveform

    // Offset-binary conversion: map [-32768..+32767] to [0..65535] by flipping MSB
    wire [15:0] unsigned_sample = {~sample_in[15], sample_in[14:0]};

    always @(posedge clk) begin
        if (!rst_n) begin
            pwm_cnt  <= 10'd0;
            duty_reg <= 10'd512; // Mid-scale 50% duty cycle (0 V AC average)
            pwm_raw  <= 1'b0;
        end else begin
            pwm_cnt <= pwm_cnt + 10'd1;

            // Update duty register when a new sample arrives; force 512 when muted
            if (sample_valid) begin
                duty_reg <= mute ? 10'd512 : unsigned_sample[15:6];
            end

            // Compare counter against duty threshold
            pwm_raw <= (pwm_cnt < duty_reg);
        end
    end

    // Open-drain output buffer: pull low when pwm_raw=0, release (high-Z) when pwm_raw=1
    assign aud_pwm = pwm_raw ? 1'bZ : 1'b0;
    assign aud_sd  = ~mute; // Enable audio amplifier only when not muted

endmodule
