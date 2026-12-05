//------------------------------------------------------------------------------
// Module: pdm_mic_rx
// Description:
//   PDM-to-PCM decimation and DC-offset removal filter for Nexys 4 DDR mic:
//     1. Synchronizes asynchronous M_DATA through a 2-FF chain.
//     2. Counts logic-1 bits across 128 PDM clocks (3.125 MHz / 128 = 24,414 Hz).
//     3. Centers count around 64 and shifts left by 9 to form signed 16-bit PCM.
//     4. Tracks and subtracts a slow Q16.8 running average to remove DC offset.
//------------------------------------------------------------------------------
module pdm_mic_rx (
    input  wire               clk,           // 100 MHz system clock
    input  wire               rst_n,         // Active-low synchronous reset
    input  wire               pdm_sample_en, // 3.125 MHz single-cycle sample strobe
    input  wire               pdm_data_in,   // Raw 1-bit PDM data from M_DATA pin
    output reg  signed [15:0] pcm_out,       // Decimated signed 16-bit PCM output
    output reg                pcm_valid      // 24,414 Hz single-cycle data-valid pulse
);

    // Two-stage flip-flop synchronizer to prevent metastability on M_DATA
    reg pdm_s0, pdm_s1;
    always @(posedge clk) begin
        if (!rst_n) begin
            pdm_s0 <= 1'b0;
            pdm_s1 <= 1'b0;
        end else begin
            pdm_s0 <= pdm_data_in;
            pdm_s1 <= pdm_s0;
        end
    end

    reg [6:0] bit_cnt;   // Decimation window counter (0..127)
    reg [7:0] ones_cnt;  // Accumulator for number of '1' bits in window (0..128)

    // Q16.8 fixed-point accumulator for slow DC baseline estimation
    reg signed [23:0] dc_avg_q8;

    // Center count around 64 (50% density = 0 amplitude) and scale by 512 (<<< 9)
    wire signed [8:0]  centered = $signed({1'b0, ones_cnt}) - 9'sd64;
    wire signed [17:0] scaled   = $signed(centered) <<< 9;

    // Saturate scaled value to signed 16-bit range [-32768, +32767]
    wire signed [15:0] raw_pcm  = (scaled > 18'sd32767)  ?  16'sd32767 :
                                  (scaled < -18'sd32768) ? -16'sd32768 : scaled[15:0];

    // Single-pole IIR low-pass filter: avg[n] = avg[n-1] + (raw[n] - avg[n-1]) / 256
    wire signed [23:0] raw_q8   = $signed(raw_pcm) <<< 8;
    wire signed [23:0] avg_next = dc_avg_q8 + ((raw_q8 - dc_avg_q8) >>> 8);

    // Subtract estimated DC offset from current raw PCM sample
    wire signed [16:0] no_dc    = $signed(raw_pcm) - $signed(dc_avg_q8[23:8]);

    always @(posedge clk) begin
        if (!rst_n) begin
            bit_cnt   <= 7'd0;
            ones_cnt  <= 8'd0;
            dc_avg_q8 <= 24'sd0;
            pcm_out   <= 16'sd0;
            pcm_valid <= 1'b0;
        end else begin
            pcm_valid <= 1'b0; // Default low; asserted for 1 cycle per 128 PDM bits

            if (pdm_sample_en) begin
                if (bit_cnt == 7'd127) begin
                    // End of 128-bit window: update DC estimator and latch saturated PCM
                    dc_avg_q8 <= avg_next;

                    if (no_dc > 17'sd32767)
                        pcm_out <= 16'sd32767;
                    else if (no_dc < -17'sd32768)
                        pcm_out <= -16'sd32768;
                    else
                        pcm_out <= no_dc[15:0];

                    pcm_valid <= 1'b1;          // Notify downstream equalizer of new sample
                    bit_cnt   <= 7'd0;          // Reset window counter
                    ones_cnt  <= {7'd0, pdm_s1};// Seed next window with current bit
                end else begin
                    // Accumulate '1' bits across the 128-cycle decimation window
                    bit_cnt  <= bit_cnt + 7'd1;
                    ones_cnt <= ones_cnt + {7'd0, pdm_s1};
                end
            end
        end
    end

endmodule
