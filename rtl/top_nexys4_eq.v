//------------------------------------------------------------------------------
// Module: top_nexys4_eq
// Description:
//   Top-level integration for Real-Time Three-Band Audio Equalizer on Digilent
//   Nexys 4 DDR (XC7A100T).
//
//   Slide-Switch & Button Mapping:
//     CPU_RESETN : Active-low system reset
//     SW[1:0]    : Bass Gain   (00=Mute, 01=0.5x, 10=1.0x, 11=2.0x)
//     SW[3:2]    : Mid Gain    (00=Mute, 01=0.5x, 10=1.0x, 11=2.0x)
//     SW[5:4]    : Treble Gain (00=Mute, 01=0.5x, 10=1.0x, 11=2.0x)
//     SW[6]      : EQ Bypass   (1=Bypass EQ, 0=EQ Active)
//     SW[12]     : Audio Mute  (1=Mute audio output, 0=Audio enabled)
//     SW[14]     : Test Mode   (0=3-Tone Chord, 1=Freq Sweep) when SW[15]=1
//     SW[15]     : Input Src   (0=Live PDM Mic, 1=Internal Sine Test Generator)
//------------------------------------------------------------------------------
module top_nexys4_eq (
    input  wire        CLK100MHZ,  // 100 MHz crystal oscillator
    input  wire        CPU_RESETN, // Active-low CPU_RESET push button
    input  wire [15:0] SW,         // 16 slide switches
    // PDM Microphone Interface
    output wire        M_CLK,      // 3.125 MHz microphone clock
    input  wire        M_DATA,     // 1-bit PDM microphone data
    output wire        M_LRSEL,    // Channel select (0 = left channel / rising edge)
    // PWM Audio Output Interface
    output wire        AUD_PWM,    // Open-drain PWM audio output
    output wire        AUD_SD,     // Audio amplifier shutdown control
    // 16 Discrete LEDs & 8-Digit 7-Segment Display
    output wire [15:0] LED,
    output wire [7:0]  AN,
    output wire        CA, CB, CC, CD, CE, CF, CG
);

    // 2-FF Reset Synchronizer
    reg rst_s0, rst_s1;
    always @(posedge CLK100MHZ) begin
        rst_s0 <= CPU_RESETN;
        rst_s1 <= rst_s0;
    end
    wire rst_n = rst_s1;

    // 2-FF Slide-Switch Synchronizer
    reg [15:0] sw_s0, sw_s1;
    always @(posedge CLK100MHZ) begin
        if (!rst_n) begin
            sw_s0 <= 16'd0;
            sw_s1 <= 16'd0;
        end else begin
            sw_s0 <= SW;
            sw_s1 <= sw_s0;
        end
    end

    // Decode synchronized switch controls
    wire [1:0] gain_bass   = sw_s1[1:0];
    wire [1:0] gain_mid    = sw_s1[3:2];
    wire [1:0] gain_treble = sw_s1[5:4];
    wire       eq_bypass   = sw_s1[6];
    wire       audio_mute  = sw_s1[12];
    wire       sweep_mode  = sw_s1[14];
    wire       src_test    = sw_s1[15];

    // 1. Clock-Enable Generation (3.125 MHz M_CLK & sample strobe)
    wire pdm_sample_en;
    clk_en_gen u_clk_en (
        .clk           (CLK100MHZ),
        .rst_n         (rst_n),
        .pdm_clk       (M_CLK),
        .pdm_sample_en (pdm_sample_en)
    );
    assign M_LRSEL = 1'b0;

    // 2. PDM Microphone Receiver (Fs = 24,414 Hz)
    wire signed [15:0] mic_pcm;
    wire               mic_valid;
    pdm_mic_rx u_mic (
        .clk           (CLK100MHZ),
        .rst_n         (rst_n),
        .pdm_sample_en (pdm_sample_en),
        .pdm_data_in   (M_DATA),
        .pcm_out       (mic_pcm),
        .pcm_valid     (mic_valid)
    );

    // 3. Internal Sine Test Generator (clocked at same 24.414 kHz strobe)
    wire signed [15:0] dds_pcm;
    tone_sweep_gen u_dds (
        .clk         (CLK100MHZ),
        .rst_n       (rst_n),
        .sample_tick (mic_valid),
        .sweep_mode  (sweep_mode),
        .sample_out  (dds_pcm)
    );

    // 4. Audio Input Source Multiplexer
    wire signed [15:0] audio_in       = src_test ? dds_pcm : mic_pcm;
    wire               audio_in_valid = mic_valid;

    // 5. Three-Band 33-Tap FIR Equalizer
    wire signed [15:0] audio_eq;
    wire               audio_eq_valid;
    fir_eq_3band u_eq (
        .clk         (CLK100MHZ),
        .rst_n       (rst_n),
        .din         (audio_in),
        .din_valid   (audio_in_valid),
        .gain_bass   (gain_bass),
        .gain_mid    (gain_mid),
        .gain_treble (gain_treble),
        .bypass      (eq_bypass),
        .dout        (audio_eq),
        .dout_valid  (audio_eq_valid)
    );

    // 6. 10-Bit PWM Audio Output Driver
    pwm_audio_out u_pwm_out (
        .clk          (CLK100MHZ),
        .rst_n        (rst_n),
        .sample_in    (audio_eq),
        .sample_valid (audio_eq_valid),
        .mute         (audio_mute),
        .aud_pwm      (AUD_PWM),
        .aud_sd       (AUD_SD)
    );

    // 7. Peak-Envelope Detector for 16-LED Thermometer Level Meter
    reg [15:0] vu_env;
    reg [7:0]  vu_cnt;
    wire [15:0] abs_eq = audio_eq[15] ? (~audio_eq + 16'd1) : audio_eq;

    always @(posedge CLK100MHZ) begin
        if (!rst_n) begin
            vu_env <= 16'd0;
            vu_cnt <= 8'd0;
        end else if (audio_eq_valid) begin
            if (abs_eq > vu_env) begin
                // Instantaneous peak attack
                vu_env <= abs_eq;
            end else begin
                // Gradual exponential decay every 16 audio samples
                vu_cnt <= vu_cnt + 8'd1;
                if (vu_cnt[3:0] == 4'hF && vu_env > 16'd128)
                    vu_env <= vu_env - (vu_env >> 4);
            end
        end
    end

    // Compare envelope against 16 linear amplitude thresholds (step = 1536)
    reg [15:0] led_bar;
    integer b;
    always @(*) begin
        for (b = 0; b < 16; b = b + 1)
            led_bar[b] = (vu_env >= ((b + 1) * 16'd1536));
    end
    assign LED = led_bar;

    // 8. Multiplexed 7-Segment Configuration Display
    seven_seg_ui u_seg (
        .clk           (CLK100MHZ),
        .rst_n         (rst_n),
        .src_test_mode (src_test),
        .sweep_mode    (sweep_mode),
        .eq_bypass     (eq_bypass),
        .gain_bass     (gain_bass),
        .gain_mid      (gain_mid),
        .gain_treble   (gain_treble),
        .an            (AN),
        .seg           ({CA, CB, CC, CD, CE, CF, CG})
    );

endmodule
