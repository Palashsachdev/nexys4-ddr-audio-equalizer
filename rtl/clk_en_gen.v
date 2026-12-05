//------------------------------------------------------------------------------
// Module: clk_en_gen
// Description:
//   Generates synchronous clock enables from the 100 MHz master board clock:
//     - pdm_clk       : 3.125 MHz square-wave clock for MEMS microphone (100 MHz / 32)
//     - pdm_sample_en : 1-cycle strobe at falling edge of pdm_clk to sample M_DATA
//------------------------------------------------------------------------------
module clk_en_gen (
    input  wire clk,            // 100 MHz system clock (10 ns period)
    input  wire rst_n,          // Active-low synchronous reset
    output reg  pdm_clk,        // 3.125 MHz microphone clock output (M_CLK)
    output reg  pdm_sample_en   // 1-cycle sample enable pulse at 3.125 MHz
);

    reg [4:0] pdm_cnt;          // 5-bit modulo-32 counter (counts 0 to 31)

    always @(posedge clk) begin
        if (!rst_n) begin
            // Reset counter and output strobes to known idle state
            pdm_cnt       <= 5'd0;
            pdm_clk       <= 1'b0;
            pdm_sample_en <= 1'b0;
        end else begin
            // Increment modulo-32 counter every 10 ns
            pdm_cnt       <= pdm_cnt + 5'd1;

            // Generate 50% duty-cycle 3.125 MHz clock: high for counts 0..15, low for 16..31
            pdm_clk       <= (pdm_cnt < 5'd16);

            // Assert 1-cycle enable pulse at count 15 (coinciding with pdm_clk falling edge)
            pdm_sample_en <= (pdm_cnt == 5'd15);
        end
    end

endmodule
