//------------------------------------------------------------------------------
// Module: seven_seg_ui
// Description:
//   8-digit multiplexed 7-segment display driver (active-low anodes & cathodes).
//   8-character status layout:
//     [7:Src] [6:EQ/b] [5:L] [4:gainB] [3:C] [2:gainM] [1:H] [0:gainT]
//     Example: "n E L1 C1 H2" -> Mic input, EQ active, Bass=1x, Mid=1x, Treble=2x
//------------------------------------------------------------------------------
module seven_seg_ui (
    input  wire       clk,           // 100 MHz system clock
    input  wire       rst_n,         // Active-low synchronous reset
    input  wire       src_test_mode, // 0 = Mic, 1 = Internal Test Source
    input  wire       sweep_mode,    // 0 = 3-Tone Chord, 1 = Sweep
    input  wire       eq_bypass,     // 0 = EQ Active ('E'), 1 = Bypass ('b')
    input  wire [1:0] gain_bass,     // Bass gain setting
    input  wire [1:0] gain_mid,      // Mid gain setting
    input  wire [1:0] gain_treble,   // Treble gain setting
    output reg  [7:0] an,            // Active-low digit anode enables
    output reg  [6:0] seg            // Active-low segments {CA, CB, CC, CD, CE, CF, CG}
);

    // 17-bit refresh counter: upper 3 bits cycle through digits 0..7 at ~763 Hz
    reg [16:0] ref_cnt;
    always @(posedge clk) begin
        if (!rst_n)
            ref_cnt <= 17'd0;
        else
            ref_cnt <= ref_cnt + 17'd1;
    end

    wire [2:0] digit_sel = ref_cnt[16:14];

    // Internal character encoding constants
    localparam [4:0]
        CH_0 = 5'd0,  CH_1 = 5'd1,  CH_2 = 5'd2,
        CH_H = 5'd3,  CH_L = 5'd4,  CH_C = 5'd5,
        CH_E = 5'd6,  CH_b = 5'd7,  CH_n = 5'd8,
        CH_t = 5'd9,  CH_S = 5'd10, CH_BLK = 5'd15;

    // Map 2-bit gain code to display character ('0', 'H' for Half, '1', or '2')
    function [4:0] gain_char;
        input [1:0] g;
        begin
            case (g)
                2'b00: gain_char = CH_0;
                2'b01: gain_char = CH_H; // 0.5x ("Half")
                2'b10: gain_char = CH_1;
                2'b11: gain_char = CH_2;
            endcase
        end
    endfunction

    reg [4:0] cur_char;

    // Multiplex anode selection and choose character for active digit
    always @(*) begin
        an = 8'hFF;
        an[digit_sel] = 1'b0; // Enable single active-low anode

        case (digit_sel)
            3'd7: cur_char = !src_test_mode ? CH_n : (sweep_mode ? CH_S : CH_t);
            3'd6: cur_char = eq_bypass ? CH_b : CH_E;
            3'd5: cur_char = CH_L;
            3'd4: cur_char = gain_char(gain_bass);
            3'd3: cur_char = CH_C;
            3'd2: cur_char = gain_char(gain_mid);
            3'd1: cur_char = CH_H;
            3'd0: cur_char = gain_char(gain_treble);
            default: cur_char = CH_BLK;
        endcase
    end

    // Active-low 7-segment cathode lookup table: {CA, CB, CC, CD, CE, CF, CG}
    always @(*) begin
        case (cur_char)
            CH_0:   seg = 7'b0000001; // '0'
            CH_1:   seg = 7'b1001111; // '1'
            CH_2:   seg = 7'b0010010; // '2'
            CH_H:   seg = 7'b1001000; // 'H' (0.5x gain)
            CH_L:   seg = 7'b1110001; // 'L' (Low / Bass label)
            CH_C:   seg = 7'b0110001; // 'C' (Center / Mid label)
            CH_E:   seg = 7'b0110000; // 'E' (EQ active)
            CH_b:   seg = 7'b1100000; // 'b' (Bypass active)
            CH_n:   seg = 7'b1101010; // 'n' (Microphone source)
            CH_t:   seg = 7'b1110000; // 't' (3-Tone test source)
            CH_S:   seg = 7'b0100100; // 'S' (Sweep test source)
            default: seg = 7'b1111111; // Blank
        endcase
    end

endmodule
