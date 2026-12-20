// NEXTGX4000 (0.6): the CPC's keyboard, for the cartridges that ask for
// keys (the 6128 Plus has one; the GX4000 none).  Keys come as PS/2 set 2
// codes ([10] toggles at each, [9] pressed, [8] E0), from the PS/2 keyboard
// and the Next's own (the firmware turns its keys into the same codes), and
// set or clear a bit of the CPC's 10 x 8 matrix: keys[row * 8 + bit], 1
// pressed.  The keypad gives the CPC's function keys f0-f9 (as on MiSTer's
// Amstrad core; F1-F12 stay the core's own keys).
//
// Tyke (Retro Port Lab).  GPL-3.0
module cpc_keys
(
	input             clk,
	input             reset,
	input      [10:0] key,
	output reg [79:0] keys = 0
);

reg       t = 0;
reg [6:0] idx;       // row * 8 + bit; 127 none
always @(*) begin
	case (key[8:0])
	// row 0: up, right, down, f9, f6, f3, small Enter, f.
	9'h175: idx = 7'd0;  9'h174: idx = 7'd1;  9'h172: idx = 7'd2;
	9'h07D: idx = 7'd3;  9'h074: idx = 7'd4;
	9'h07A: idx = 7'd5;  9'h15A: idx = 7'd6;  9'h071: idx = 7'd7;
	// row 1: left, Copy, f7, f8, f5, f1, f2, f0
	9'h16B: idx = 7'd8;  9'h011: idx = 7'd9;  9'h111: idx = 7'd9;
	9'h06C: idx = 7'd10; 9'h075: idx = 7'd11;
	9'h073: idx = 7'd12; 9'h069: idx = 7'd13;
	9'h072: idx = 7'd14; 9'h070: idx = 7'd15;
	// row 2: Clr, [, Return, ], f4, Shift, \, Ctrl
	9'h171: idx = 7'd16; 9'h054: idx = 7'd17; 9'h05A: idx = 7'd18; 9'h05B: idx = 7'd19;
	9'h06B: idx = 7'd20; 9'h012: idx = 7'd21; 9'h059: idx = 7'd21;
	9'h05D: idx = 7'd22; 9'h061: idx = 7'd22; 9'h014: idx = 7'd23; 9'h114: idx = 7'd23;
	// row 3: ^ (=), -, @ ('), P, ;, : (`), /, .
	9'h055: idx = 7'd24; 9'h04E: idx = 7'd25; 9'h052: idx = 7'd26; 9'h04D: idx = 7'd27;
	9'h04C: idx = 7'd28; 9'h00E: idx = 7'd29; 9'h04A: idx = 7'd30; 9'h049: idx = 7'd31;
	// row 4: 0 9 O I L K M ,
	9'h045: idx = 7'd32; 9'h046: idx = 7'd33; 9'h044: idx = 7'd34; 9'h043: idx = 7'd35;
	9'h04B: idx = 7'd36; 9'h042: idx = 7'd37; 9'h03A: idx = 7'd38; 9'h041: idx = 7'd39;
	// row 5: 8 7 U Y H J N Space
	9'h03E: idx = 7'd40; 9'h03D: idx = 7'd41; 9'h03C: idx = 7'd42; 9'h035: idx = 7'd43;
	9'h033: idx = 7'd44; 9'h03B: idx = 7'd45; 9'h031: idx = 7'd46; 9'h029: idx = 7'd47;
	// row 6: 6 5 R T G F B V
	9'h036: idx = 7'd48; 9'h02E: idx = 7'd49; 9'h02D: idx = 7'd50; 9'h02C: idx = 7'd51;
	9'h034: idx = 7'd52; 9'h02B: idx = 7'd53; 9'h032: idx = 7'd54; 9'h02A: idx = 7'd55;
	// row 7: 4 3 E W S D C X
	9'h025: idx = 7'd56; 9'h026: idx = 7'd57; 9'h024: idx = 7'd58; 9'h01D: idx = 7'd59;
	9'h01B: idx = 7'd60; 9'h023: idx = 7'd61; 9'h021: idx = 7'd62; 9'h022: idx = 7'd63;
	// row 8: 1 2 Esc Q Tab A Caps Lock Z
	9'h016: idx = 7'd64; 9'h01E: idx = 7'd65; 9'h076: idx = 7'd66; 9'h015: idx = 7'd67;
	9'h00D: idx = 7'd68; 9'h01C: idx = 7'd69; 9'h058: idx = 7'd70; 9'h01A: idx = 7'd71;
	// row 9: Del (Backspace); the rest is the first joystick
	9'h066: idx = 7'd79;
	default: idx = 7'd127;
	endcase
end

always @(posedge clk) begin
	t <= key[10];
	if (reset) keys <= 0;
	else if (t != key[10] && idx != 7'd127) keys[idx] <= key[9];
end

endmodule
