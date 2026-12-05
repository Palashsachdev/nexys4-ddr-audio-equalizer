//------------------------------------------------------------------------------
// Module: fir_eq_3band
// Description:
//   3-Band 33-Tap FIR Equalizer using sequential Multiply-Accumulate (MAC):
//     y_b[n] = sum_{k=0}^{32} h_b[k] * x[n - k]
//
//   Frequency Bands (Fs = 24,414 Hz, symmetric linear-phase group delay = 16 samples):
//     - Bass   (Low-Pass)  : 0 - 1.2 kHz
//     - Mid    (Band-Pass) : 1.2 - 4.5 kHz
//     - Treble (High-Pass) : 4.5 - 12.2 kHz
//
//   Gain encoding: 00 = Mute (0x), 01 = 0.5x, 10 = 1.0x, 11 = 2.0x
//------------------------------------------------------------------------------
module fir_eq_3band #(
    parameter LPF_INIT = "fir_lpf.hex",
    parameter BPF_INIT = "fir_bpf.hex",
    parameter HPF_INIT = "fir_hpf.hex"
)(
    input  wire               clk,         // 100 MHz system clock
    input  wire               rst_n,       // Active-low synchronous reset
    input  wire signed [15:0] din,         // Signed 16-bit input audio sample
    input  wire               din_valid,   // 1-cycle strobe indicating new sample
    input  wire        [1:0]  gain_bass,   // Bass band gain selector
    input  wire        [1:0]  gain_mid,    // Midrange band gain selector
    input  wire        [1:0]  gain_treble, // Treble band gain selector
    input  wire               bypass,      // 1 = bypass equalizer, 0 = active EQ
    output reg  signed [15:0] dout,        // Equalized and saturated 16-bit output
    output reg                dout_valid   // 1-cycle strobe indicating valid output
);

    localparam TAPS = 33;

    // 33-tap Q1.15 signed coefficient ROMs for Low-Pass, Band-Pass, and High-Pass filters
    reg signed [15:0] rom_lpf [0:TAPS-1];
    reg signed [15:0] rom_bpf [0:TAPS-1];
    reg signed [15:0] rom_hpf [0:TAPS-1];

    initial begin
        $readmemh(LPF_INIT, rom_lpf);
        $readmemh(BPF_INIT, rom_bpf);
        $readmemh(HPF_INIT, rom_hpf);
    end

    // 64-entry circular delay line storing recent input samples x[n-k]
    reg signed [15:0] samp_buf [0:63];
    reg [5:0] wr_ptr;
    integer i;

    // FSM state encoding
    localparam ST_IDLE = 2'd0; // Wait for next 24.414 kHz audio sample
    localparam ST_MAC  = 2'd1; // Stream 33 taps through parallel MAC units
    localparam ST_MIX  = 2'd2; // Apply band gains, sum, saturate, and output

    reg [1:0]  state;
    reg [5:0]  tap_idx;
    reg        mac_en;

    // Pipeline registers for synchronous ROM/RAM read before multiplication
    reg signed [15:0] sample_pipe;
    reg signed [15:0] coeff_lp_pipe, coeff_bp_pipe, coeff_hp_pipe;
    reg signed [15:0] din_latched;

    // 40-bit signed accumulators prevent overflow across 33 Q1.15 x Q1.15 products
    reg signed [39:0] acc_lp, acc_bp, acc_hp;

    // Circular buffer read address: walks backward from newest sample (wr_ptr - tap_idx)
    wire [5:0] rd_addr = wr_ptr - tap_idx;

    // Shift-and-add gain scaling helper returning sign-extended 20-bit result
    function signed [19:0] apply_gain;
        input signed [15:0] band_val;
        input [1:0] g;
        reg signed [19:0] ext;
        begin
            ext = {{4{band_val[15]}}, band_val};
            case (g)
                2'b00:   apply_gain = 20'sd0;      // 0x (Mute)
                2'b01:   apply_gain = ext >>> 1;   // 0.5x (-6 dB)
                2'b10:   apply_gain = ext;         // 1.0x (0 dB)
                2'b11:   apply_gain = ext <<< 1;   // 2.0x (+6 dB)
                default: apply_gain = ext;
            endcase
        end
    endfunction

    // Round Q2.30 accumulator values (+0.5 LSB = 16384) and shift right by 15 to Q1.15
    wire signed [24:0] lp_q15 = (acc_lp + 40'sd16384) >>> 15;
    wire signed [24:0] bp_q15 = (acc_bp + 40'sd16384) >>> 15;
    wire signed [24:0] hp_q15 = (acc_hp + 40'sd16384) >>> 15;

    // Combine gain-weighted frequency bands in an extended 20-bit signed adder
    wire signed [19:0] eq_sum = apply_gain(lp_q15[15:0], gain_bass) +
                                apply_gain(bp_q15[15:0], gain_mid)  +
                                apply_gain(hp_q15[15:0], gain_treble);

    always @(posedge clk) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            wr_ptr        <= 6'd0;
            tap_idx       <= 6'd0;
            mac_en        <= 1'b0;
            sample_pipe   <= 16'sd0;
            coeff_lp_pipe <= 16'sd0;
            coeff_bp_pipe <= 16'sd0;
            coeff_hp_pipe <= 16'sd0;
            din_latched   <= 16'sd0;
            acc_lp        <= 40'sd0;
            acc_bp        <= 40'sd0;
            acc_hp        <= 40'sd0;
            dout          <= 16'sd0;
            dout_valid    <= 1'b0;
            for (i = 0; i < 64; i = i + 1)
                samp_buf[i] <= 16'sd0;
        end else begin
            dout_valid <= 1'b0;
            mac_en     <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (din_valid) begin
                        // Store new input sample in circular buffer and reset accumulators
                        wr_ptr                  <= wr_ptr + 6'd1;
                        samp_buf[wr_ptr + 6'd1] <= din;
                        din_latched             <= din;
                        acc_lp                  <= 40'sd0;
                        acc_bp                  <= 40'sd0;
                        acc_hp                  <= 40'sd0;
                        tap_idx                 <= 6'd0;
                        state                   <= ST_MAC;
                    end
                end

                ST_MAC: begin
                    // Fetch sample x[n-k] and 3 filter coefficients h[k] into pipeline regs
                    sample_pipe   <= samp_buf[rd_addr];
                    coeff_lp_pipe <= rom_lpf[tap_idx];
                    coeff_bp_pipe <= rom_bpf[tap_idx];
                    coeff_hp_pipe <= rom_hpf[tap_idx];
                    mac_en        <= 1'b1;

                    if (tap_idx == TAPS - 1)
                        state <= ST_MIX;      // All 33 taps fetched; drain final MAC cycle
                    else
                        tap_idx <= tap_idx + 6'd1;
                end

                ST_MIX: begin
                    // Wait 1 cycle for final pipelined product to accumulate
                    if (!mac_en) begin
                        if (bypass)
                            dout <= din_latched;
                        else if (eq_sum > 20'sd32767)
                            dout <= 16'sd32767;     // Positive saturation clamp
                        else if (eq_sum < -20'sd32768)
                            dout <= -16'sd32768;    // Negative saturation clamp
                        else
                            dout <= eq_sum[15:0];

                        dout_valid <= 1'b1;
                        state      <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase

            // Parallel DSP48 multiply-accumulate execution
            if (mac_en) begin
                acc_lp <= acc_lp + ($signed(sample_pipe) * $signed(coeff_lp_pipe));
                acc_bp <= acc_bp + ($signed(sample_pipe) * $signed(coeff_bp_pipe));
                acc_hp <= acc_hp + ($signed(sample_pipe) * $signed(coeff_hp_pipe));
            end
        end
    end

endmodule
