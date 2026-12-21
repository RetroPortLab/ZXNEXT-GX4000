// NEXTGX4000 core: the Amstrad GX4000 (rtl/gx4000.sv: MiSTer's Amstrad CPC
// parts with NEXTGX4000's Plus ASIC) with the Next's I/O.  The shell is
// NEXT7800's (a7800next_core.v): the control CPU and its firmware, the pads
// (next_joystick, Start + Z for the menu), the light gun, the sound's
// low-pass, stereo / mono and jack DAC, the SRAM's two-slot sequencer.
//
// Clock: clk_sys is 64.45 MHz (clocks_gx.v): four clocks a hi-res pixel
// (ce_16), as MiSTer runs the CPC; a CPC line (64 us, 1024 pixels) is 4096
// clocks, exactly two 858-clock 480p lines or three 1573-clock 720p lines
// (the CPC 0.7 % fast, as NEXT7800 runs a PAL 7800).
// The SRAM's sequencer runs on clk_sys itself (no clk_mem: four times
// 64 MHz is too fast for the pins): four steps, slot B (the control CPU)
// steps 0-1, slot A (the cartridge's ROM, for the CPU) steps 2-3.
//
// core_cfg (control CPU register 0x1C):
//   [0]     run (0 holds the console in reset)
//   [10:9]  the AY's voices: 0 A left, B middle, C right (ABC); 1 A left,
//           C middle, B right (ACB); 2 all in the middle
//   [11]    Mega Drive pads (else Atari sticks)
//   [12]    player 1 on the right-hand port
//   [14:13] low-pass: 0 off, 1 light, 2 strong
//   [15]    mono
//   [16]    the pads held off (the menu is open)
//   [17]    the border shown (else the picture is the screen alone)
//   [18]    light gun (the Trojan Light Phazer, on the AUX socket)
//   [19]    analogue joystick (ADC 0 / 1 from player 1's d-pad or the mouse)
//   [20]    paused (the menu is open, with "pause with the menu" on)
//   [23:21] the light gun's aim (the sensor 2 pixels later a step)
//   [25:24] the light gun's crosshair: 0 small, 1 medium, 2 big, 3 none
// core_cfg2 (0x2D): a job for each pad button, 4 bits each: B, C, Z, Y, X,
//   A, Start, Mode (bits 3:0 = B): 0 none, 1 fire 1, 2 fire 2, 3 pause,
//   5 reset
// core_cfg6 (0x31): the mouse's packets as MiSTer's ps2_mouse
// core_cfg8: [11:0] player 1's joystick bits from the keyboard, [23:12] 2's
//
// core_status (0x1D): [0] the ASIC unlocked, [15] paused
// core_status2 (0x1E): [9:0] the console's lines a frame, [10] clk_sys is
//   locked
//
// SRAM map (bytes):
//   0x000000  the cartridge, 32 pages of 16 KB (512 KB)
//
// GPL-3.0 (Tyke / Retro Port Lab; the CPC's parts: Sorgelig, gyurco and
// the CoreAmstrad authors, GPL)

module gx4000next_core
(
	input         clk_sys,       // 64.45 MHz
	input         reset,

	// SRAM
	output reg [20:0] sram_a = 0,
	output reg [15:0] sram_dout = 0,
	(* dont_touch = "true" *)
	output reg [15:0] sram_dout_en = 0,   // (a copy for each pin: each goes in its I/O block)
	input  [15:0] sram_din,
	output        sram_ce_n,
	output reg    sram_oe_n = 1,
	output reg    sram_we_n = 1,
	output reg    sram_ub_n = 0,
	output reg    sram_lb_n = 0,

	// SD card
	output        sd_cs_n,
	output        sd_cs1_n,
	output        sd_sclk,
	output        sd_mosi,
	input         sd_miso,

	// PS/2
	input   [1:0] ps2_clk_in,
	input   [1:0] ps2_dat_in,
	output  [1:0] ps2_clk_low,
	output  [1:0] ps2_dat_low,

	// Next keyboard, joysticks, buttons
	output  [7:0] keyb_row_n,
	input   [6:0] keyb_col_n,
	input   [5:0] joy_pins,
	output        joy_sel,
	input   [2:0] buttons_n,
	output        uart_tx,

	// video (to video_gx, clk_sys)
	output  [5:0] vid_r, vid_g, vid_b,
	output        vid_ce,
	output        vid_hbl, vid_vbl,
	output        vid_hs, vid_vs,
	output        vid_blank,     // paused: no picture
	output        vid_border,
	input         fit_win,       // (0.13) Picture > Size: fit (the window: the whole screen)    // the border shown (video_gx frames the picture with it)
	input         locked_sys,
	input   [9:0] vid_lines,
	output        io_osd,
	output        io_strobe,
	output [15:0] io_din,

	// audio
	output        audio_l,
	output        audio_r,
	output [15:0] pcm_l,
	output [15:0] pcm_r,
	output reg    pcm_ce = 0,

	output  [7:0] misc,
	output [15:0] video_cfg,
	output [31:0] pos_cfg,     // the picture's position (0x32)

	// (0.4) the frame buffer's SRAM port (video_gx), through slot B
	input         fb_req,
	input         fb_we,
	input  [20:0] fb_addr,
	input  [15:0] fb_wd,
	output reg    fb_ack = 0,
	output reg    fb_rvalid = 0,
	output [15:0] fb_rdata
);

assign sram_ce_n = 1'b0;

// ------------------------------------------------------------------ control CPU
wire [55:0] keyb_matrix;
wire  [5:0] joy_l, joy_r, ext_l, ext_r;
wire [31:0] core_cfg, core_cfg2, core_cfg3, core_cfg4, core_cfg5, core_cfg6, core_cfg8;
wire        soc_uart_tx;
wire  [7:0] post_code;
wire        dl_req_t;
reg         dl_ack_t = 0;
wire        dl_rd;
wire [20:0] dl_addr;
wire [15:0] dl_data;
reg  [15:0] dl_q = 0;
wire [10:0] ps2_key;
wire [31:0] core_status, core_status2;

reg [2:0] btn_s1 = 0, btn_s2 = 0;
always @(posedge clk_sys) begin btn_s1 <= ~buttons_n; btn_s2 <= btn_s1; end

wire soc_sd_cs_n, soc_sd_card, soc_flash;
assign sd_cs_n  = soc_sd_cs_n |  soc_sd_card | soc_flash;
assign sd_cs1_n = soc_sd_cs_n | ~soc_sd_card | soc_flash;

localparam FW_WORDS = 14336;    // 56 KB, 14 block RAMs (fw_a.hex ... fw_n.hex)
host_soc #(
	.RAM_WORDS(FW_WORDS),
	.MS_DIV   (64446),          // 64.446 MHz: 64447 clocks a ms
	.UART_DIV (558),            // 559 clocks a bit: 115289 baud
	.STACK    (FW_WORDS * 4)
) soc (
	.clk          (clk_sys),
	.reset        (reset),
	.io_osd       (io_osd),
	.io_strobe    (io_strobe),
	.io_din       (io_din),
	.sd_cs_n      (soc_sd_cs_n),
	.sd_card      (soc_sd_card),
	.sd_flash     (soc_flash),
	.sd_sclk      (sd_sclk),
	.sd_mosi      (sd_mosi),
	.sd_miso      (sd_miso),
	.ps2_clk_in   (ps2_clk_in),
	.ps2_dat_in   (ps2_dat_in),
	.ps2_clk_low  (ps2_clk_low),
	.ps2_dat_low  (ps2_dat_low),
	.keyb_matrix  (keyb_matrix),
	.joy_l        (joy_l),
	.joy_r        (joy_r),
	.buttons      (btn_s2),
	.joy_raw      ({ext_r[5], ext_l[5], ext_r[4:0], joy_r, ext_l[4:0], joy_l}),
	.uart_tx      (soc_uart_tx),
	.i2c_in       (2'b11),
	.i2c_low      (),
	.post_code    (post_code),
	.trap         (),
	.misc         (misc),
	.video_cfg    (video_cfg),
	.core_cfg     (core_cfg),
	.core_status  (core_status),
	.core_status2 (core_status2),
	.core_status3 (32'd0),
	.dl_req_t     (dl_req_t),
	.dl_ack_t     (dl_ack_t),
	.dl_rd        (dl_rd),
	.dl_addr      (dl_addr),
	.dl_data      (dl_data),
	.dl_q         (dl_q),
	.dl_last      (),
	.core_cfg2    (core_cfg2),
	.core_cfg3    (core_cfg3),
	.core_cfg4    (core_cfg4),
	.core_cfg5    (core_cfg5),
	.core_cfg6    (core_cfg6),
	.core_cfg7    (pos_cfg),
	.core_cfg8    (core_cfg8),
	.key          (ps2_key),
	.blk_rd       (4'd0),
	.blk_wr       (4'd0),
	.blk_lba      (128'd0),
	.blk_ack      (),
	.blk_res      (),
	.buff_addr    (),
	.buff_dout    (),
	.buff_wr      (),
	.buff_din     (32'd0),
	.img_mounted  (),
	.img_size     (),
	.img_readonly ()
);

next_keyb keyb (.clk(clk_sys), .row_n(keyb_row_n), .col_n(keyb_col_n), .matrix(keyb_matrix));

reg  [31:0] cfg = 0, cfg2 = 0, cfg6 = 0;
always @(posedge clk_sys) begin cfg <= core_cfg; cfg2 <= core_cfg2; cfg6 <= core_cfg6; end

wire md_en = cfg[11];
wire joy_p7;
next_joystick #(.SLOT(128894), .STEP(772), .MID(680)) joy   // 2 ms, 12 us at 64.45 MHz
(
	.clk  (clk_sys),
	.p1(joy_pins[0]), .p2(joy_pins[1]), .p3(joy_pins[2]), .p4(joy_pins[3]), .p6(joy_pins[4]), .p9(joy_pins[5]),
	.md_en(md_en),
	.sel  (joy_sel),
	.p7   (joy_p7),
	.joy_l(joy_l),
	.joy_r(joy_r),
	.ext_l(ext_l),
	.ext_r(ext_r)
);
// (pin 7 is the pads' select line with Mega Drive pads, else the debug UART)
assign uart_tx = md_en ? joy_p7 : soc_uart_tx;

// ------------------------------------------------------------------ settings
wire       run        = cfg[0];
wire [1:0] ay_layout  = cfg[10:9];
wire       joyswap    = cfg[12];
wire [1:0] lp_mode    = cfg[14:13];
wire       mono       = cfg[15];
wire       pads_off   = cfg[16];
wire       show_border= cfg[17];
wire       gun_en     = cfg[18];
wire       analog_en  = cfg[19];
wire       menu_pause = cfg[20];
wire [2:0] gun_tune   = cfg[23:21];
wire [1:0] gun_size   = cfg[25:24];
wire [24:0] ps2_mouse = cfg6[24:0];

reg  [3:0] run_s = 0;
always @(posedge clk_sys) run_s <= {run_s[2:0], run & ~reset};
wire       core_reset_c = ~run_s[3];

// ------------------------------------------------------------------ pads
// A port's buttons, a bit each: {Mode, Start, A, X, Y, Z, C, B}
function [7:0] pad_btn(input [5:0] j, input [5:0] e);
	pad_btn = {e[5], e[4], e[3], e[2], e[1], e[0], j[5], j[4]};
endfunction
// the jobs (core_cfg2): [0] right [1] left [2] down [3] up [4] fire 1
// [5] fire 2 [6] pause [8] reset
function [11:0] pad_joy(input [5:0] j, input [5:0] e, input [31:0] map);
	integer b;
	reg [7:0] p;
	begin
		p = pad_btn(j, e);
		pad_joy = {8'd0, j[3:0]};
		for (b = 0; b < 8; b = b + 1)
			if (p[b])
				case (map[b * 4 +: 4])
					4'd1: pad_joy[4] = 1'b1;
					4'd2: pad_joy[5] = 1'b1;
					4'd3: pad_joy[6] = 1'b1;
					4'd5: pad_joy[8] = 1'b1;
					default: ;
				endcase
	end
endfunction

reg  [23:0] cfg8 = 0;
always @(posedge clk_sys) cfg8 <= core_cfg8[23:0];
wire [11:0] kjoy  = cfg8[11:0];
wire [11:0] kjoy2 = cfg8[23:12];

// Start + Z opens the menu (NEXT7800 0.21's start_gate: neither goes
// through to the game on the way to the chord)
wire [7:0] pb_l0 = pad_btn(joy_l, md_en ? ext_l : 6'd0);
wire [7:0] pb_r0 = pad_btn(joy_r, md_en ? ext_r : 6'd0);
wire       st_l, st_r, zt_l, zt_r;
start_gate #(.T(23'd6444755)) sg_l (.clk(clk_sys), .start(pb_l0[6]), .z(pb_l0[2]), .out(st_l));
start_gate #(.T(23'd6444755)) sg_r (.clk(clk_sys), .start(pb_r0[6]), .z(pb_r0[2]), .out(st_r));
start_gate #(.T(23'd6444755)) zg_l (.clk(clk_sys), .start(pb_l0[2]), .z(pb_l0[6]), .out(zt_l));
start_gate #(.T(23'd6444755)) zg_r (.clk(clk_sys), .start(pb_r0[2]), .z(pb_r0[6]), .out(zt_r));
reg  chord_l = 0, chord_r = 0;
always @(posedge clk_sys) begin
	if (pb_l0[6] & pb_l0[2]) chord_l <= 1; else if (~|pb_l0 && ~|joy_l[3:0]) chord_l <= 0;
	if (pb_r0[6] & pb_r0[2]) chord_r <= 1; else if (~|pb_r0 && ~|joy_r[3:0]) chord_r <= 0;
end
wire  [5:0] ext_lg = md_en ? {ext_l[5], st_l, ext_l[3:1], zt_l} : 6'd0;
wire  [5:0] ext_rg = md_en ? {ext_r[5], st_r, ext_r[3:1], zt_r} : 6'd0;
wire [11:0] pj_l = (chord_l | (pb_l0[6] & pb_l0[2])) ? 12'd0 : pad_joy(joy_l, ext_lg, cfg2);
wire [11:0] pj_r = (chord_r | (pb_r0[6] & pb_r0[2])) ? 12'd0 : pad_joy(joy_r, ext_rg, cfg2);
wire [11:0] joy0 = pads_off ? 12'd0 : (joyswap ? pj_r : pj_l) | kjoy;   // player 1
wire [11:0] joy1 = pads_off ? 12'd0 : (joyswap ? pj_l : pj_r) | kjoy2;  // player 2

// a pad's reset job: the console restarts (the cartridge stays)
reg  [21:0] pad_rst = 0;
always @(posedge clk_sys) begin
	if (joy0[8] | joy1[8]) pad_rst <= 22'h3FFFFF;
	else if (pad_rst != 0) pad_rst <= pad_rst - 1'd1;
end
wire core_reset = core_reset_c | (pad_rst != 0);

// paused: a pad's pause job flips it (or F6), or the menu while it is open
reg  pz_d = 0, halt = 0, k_halt = 0, key_t = 0, k_halt_d = 0;
always @(posedge clk_sys) begin
	key_t <= ps2_key[10];
	if (key_t != ps2_key[10] && ps2_key[8:0] == 9'h00B) k_halt <= ps2_key[9];
	pz_d <= joy0[6] | joy1[6];
	k_halt_d <= k_halt;
	if (core_reset) halt <= 0;
	else if ((k_halt & ~k_halt_d) | ((joy0[6] | joy1[6]) & ~pz_d)) halt <= ~halt;
end
wire paused = (halt | menu_pause) & ~core_reset;
assign vid_blank = paused;

// ------------------------------------------------------------------ the analogue port
// ADC 0 / 1 (X / Y): player 1's d-pad (0, 32 or 63), or the mouse where it
// has moved; the rest as a Plus with nothing plugged in
reg  [5:0] ax = 6'd32, ay = 6'd32;
reg        ms_t = 0, ms_used = 0;
reg  [7:0] mx_acc = 8'd128, my_acc = 8'd128;
always @(posedge clk_sys) begin
	ms_t <= ps2_mouse[24];
	if (ms_t != ps2_mouse[24]) begin
		ms_used <= 1;
		mx_acc <= sat8(mx_acc, ps2_mouse[15:8], ps2_mouse[4]);
		my_acc <= sat8(my_acc, ~ps2_mouse[23:16] + 1'd1, ~ps2_mouse[5]);
	end
	if (joy0[3:0] != 0) ms_used <= 0;
	ax <= ms_used ? mx_acc[7:2] : joy0[1] ? 6'd0 : joy0[0] ? 6'd63 : 6'd32;
	ay <= ms_used ? my_acc[7:2] : joy0[3] ? 6'd0 : joy0[2] ? 6'd63 : 6'd32;
end
function [7:0] sat8(input [7:0] a, input [7:0] d, input neg);
	reg [9:0] s;
	begin
		s = {2'b00, a} + {{2{neg}}, d};
		sat8 = s[9] ? 8'd0 : s[8] ? 8'd255 : s[7:0];
	end
endfunction
wire [47:0] adc = analog_en ? {6'd0, 6'h3F, 6'd0, 6'h3F, 6'h3F, 6'h3F, ay, ax}
                            : {6'd0, 6'h3F, 6'd0, 6'h3F, 6'h3F, 6'h3F, 6'h3F, 6'h3F};

// ------------------------------------------------------------------ the console
reg  [1:0] ce_div = 0;
always @(posedge clk_sys) ce_div <= ce_div + 1'd1;
wire       ce_16 = ce_div == 2'd0 && !paused;

wire [18:0] rom_a;
wire        rom_sel;
wire  [7:0] rom_q;
wire [11:0] rgb;
wire        pix_blank, pix_ink, c_hs, c_vs, unlocked;
wire  [7:0] ch_a, ch_b, ch_c;
wire        lpen;

// pads to the CPC's bits: [0] up [1] down [2] left [3] right [4] fire 1 [5] fire 2
// (the light gun's trigger is fire 2 of joystick 0)
wire gun_trigger;
wire [5:0] cj1 = {joy0[5] | (gun_en & gun_trigger), joy0[4], joy0[0], joy0[1], joy0[2], joy0[3]};
wire [5:0] cj2 = {joy1[5], joy1[4], joy1[0], joy1[1], joy1[2], joy1[3]};

// (0.6) the CPC's keyboard, from the keys the firmware sends (0x20)
wire [79:0] cpc_key_m;
cpc_keys cpc_kb (.clk(clk_sys), .reset(reset), .key(ps2_key), .keys(cpc_key_m));

gx4000 console
(
	.clk      (clk_sys),
	.ce_16    (ce_16),
	.reset    (core_reset),
	.joy1     (analog_en ? {cj1[5:4], 4'd0} : cj1),
	.joy2     (cj2),
	.keys     (cpc_key_m),
	.adc      (adc),
	.lpen     (gun_en & lpen),
	.rom_a    (rom_a),
	.rom_sel  (rom_sel),
	.rom_q    (rom_q),
	.rgb      (rgb),
	.pix_blank(pix_blank),
	.pix_ink  (pix_ink),
	.hsync    (c_hs),
	.vsync    (c_vs),
	.ch_a     (ch_a),
	.ch_b     (ch_b),
	.ch_c     (ch_c),
	.unlocked (unlocked)
);

wire gun_target, gun_sensor;
reg  gun_hde = 0;   // (0.15) the frame's ink columns, on every line
wire gun_draw = gun_en & gun_target & (gun_size != 2'd3);   // (crosshair "none": not drawn)
// ------------------------------------------------------------------ video out
// Two hi-res pixels make one (a mode 1 pixel, 8 MHz): their mean, so mode 2
// is kept as a blend.  The picture window: the screen alone (320 pixels,
// from the first ink pixel of the line before; the lines that had ink in
// the last frame), or with 13 / 14 pixels and 20 lines of border round it.
reg  [11:0] p0 = 0;
reg         ph2 = 0;
reg   [4:0] rs = 0, gs = 0, bs = 0;
reg         ce8 = 0;
reg  [10:0] hcnt = 0;            // hi-res pixels since HSYNC
reg  [10:0] ink_x0 = 11'd160, ink_x0n = 11'd160;
reg         ink_seen = 0, ink_pd = 0;
reg   [8:0] lcnt = 0, ink_y0 = 9'd40, ink_y1 = 9'd239, ink_y0n = 0, ink_y1n = 0;
reg         line_ink = 0, vs_d = 0, hs_d = 0;
// (0.13) for Picture > Size: fit, the window is the whole screen: its
// leftmost and rightmost ink pixels over the last frame
reg  [10:0] ink_x1n = 0, fx0n = 11'h7FF, fx1n = 0, fx0 = 11'd160, fx1 = 11'd799;
always @(posedge clk_sys) begin
	ce8 <= 0;
	if (ce_16) begin
		ink_pd <= pix_ink;
		hs_d   <= c_hs;
		vs_d   <= c_vs;
		hcnt   <= (c_hs & ~hs_d) ? 11'd0 : (hcnt == 11'd2047 ? hcnt : hcnt + 1'd1);
		if (pix_ink & ~ink_pd & ~line_ink) begin ink_x0n <= hcnt; line_ink <= 1; end
		if (pix_ink) ink_x1n <= hcnt;
		if (c_hs & ~hs_d) begin
			lcnt <= (lcnt == 9'd511) ? lcnt : lcnt + 1'd1;
			if (line_ink) begin
				ink_x0 <= ink_x0n;
				if (ink_x0n < fx0n) fx0n <= ink_x0n;
				if (ink_x1n > fx1n) fx1n <= ink_x1n;
				if (!ink_seen) ink_y0n <= lcnt;
				ink_y1n  <= lcnt;
				ink_seen <= 1;
			end
			line_ink <= 0;
		end
		if (c_vs & ~vs_d) begin
			lcnt <= 0;
			if (ink_seen) begin ink_y0 <= ink_y0n; ink_y1 <= ink_y1n; fx0 <= fx0n; fx1 <= fx1n; end
			fx0n <= 11'h7FF; fx1n <= 0;
			ink_seen <= 0;
		end
		ph2 <= ~ph2;
		if (!ph2) p0 <= rgb;
		else begin
			// (0.13) the light gun's crosshair, white (it was never drawn)
			rs <= gun_draw ? 5'd30 : {1'b0, p0[11:8]} + {1'b0, rgb[11:8]};
			gs <= gun_draw ? 5'd30 : {1'b0, p0[7:4]}  + {1'b0, rgb[7:4]};
			bs <= gun_draw ? 5'd30 : {1'b0, p0[3:0]}  + {1'b0, rgb[3:0]};
			ce8 <= 1;
		end
	end
end
// (4-bit sums of two: 5 bits, to 6)
assign vid_r = {rs, rs[4]};
assign vid_g = {gs, gs[4]};
assign vid_b = {bs, bs[4]};
assign vid_ce = ce8;
// (0.13) fit: from the frame's first ink pixel to its last (at most 448
// pixels, the frame buffer's line); else 320 from the line's first
wire [10:0] fwr = fx1 - fx0 + 11'd2;
wire [10:0] fwm = show_border ? 11'd844 : 11'd896;
wire [10:0] fw  = fx1 < fx0 ? 11'd640 : fwr > fwm ? fwm : fwr;
wire [10:0] wx0 = fit_win ? (show_border ? fx0 - 11'd26 : fx0) : show_border ? ink_x0 - 11'd26 : ink_x0;
wire [10:0] wx1 = fit_win ? (show_border ? fx0 + fw + 11'd26 : fx0 + fw)
                          : show_border ? ink_x0 + 11'd668 : ink_x0 + 11'd640;
wire  [8:0] wy0 = show_border ? ink_y0 - 9'd20 : ink_y0;
wire  [8:0] wy1 = show_border ? ink_y1 + 9'd20 : ink_y1;
reg         hbl_r = 1, vbl_r = 1;
always @(posedge clk_sys) if (ce8) begin
	hbl_r <= !(hcnt >= wx0 && hcnt < wx1);
	gun_hde <= hcnt >= fx0 && hcnt < fx0 + fw;
	vbl_r <= !(lcnt >= wy0 && lcnt <= wy1);
end
assign vid_hbl = hbl_r;
assign vid_vbl = vbl_r;
assign vid_hs  = c_hs;
assign vid_vs  = c_vs;
assign vid_border = show_border;

// the light gun: the mouse aims it (MiSTer's lightgun.sv), its left button
// is the trigger; the crosshair is drawn on the picture
lightgun lightgun
(
	.CLK         (clk_sys),
	.RESET       (core_reset),
	.MOUSE       (ps2_mouse),
	.MOUSE_XY    (1'b1),
	.LIGHT       (rgb[11:10] != 0 || rgb[7:6] != 0 || rgb[3:2] != 0),
	.H_WIDTH     (fw[10:1]),
	.JOY_X       (8'd0),
	.JOY_Y       (8'd0),
	.JOY_TRIG    (1'b0),
	// (0.15) HDE on every line, also above and below the picture: the gun
	// starts its line count where HDE ends on a line outside VDE, and the
	// ink alone never gave it one, so the count ran on, the crosshair's row
	// never matched (no horizontal line) and the aim's height was lost
	.HDE         (gun_hde),
	.VDE         (lcnt >= ink_y0 && lcnt <= ink_y1),
	.CE_PIX      (ce8),
	.BTN_MODE    (1'b1),
	.SIZE        (gun_size),
	.SENSOR_DELAY(8'd8 + {4'd0, gun_tune, 1'b0}),
	.LINE_DELAY  (8'd0),
	.TARGET      (gun_target),
	.SENSOR      (gun_sensor),
	.TRIGGER     (gun_trigger)
);
assign lpen = gun_sensor;

// ------------------------------------------------------------------ sound
// The AY's voices (0-255 each) placed left / middle / right: the middle one
// half on each side, as a CPC's stereo jack does it
reg  [9:0] mix_l = 0, mix_r = 0;
always @(posedge clk_sys) begin
	case (ay_layout)
		2'd1: begin mix_l <= {1'b0, ch_a, 1'b0} + {2'b00, ch_c}; mix_r <= {1'b0, ch_b, 1'b0} + {2'b00, ch_c}; end
		2'd2: begin mix_l <= {2'b00, ch_a} + {2'b00, ch_b} + {2'b00, ch_c}; mix_r <= {2'b00, ch_a} + {2'b00, ch_b} + {2'b00, ch_c}; end
		default: begin mix_l <= {1'b0, ch_a, 1'b0} + {2'b00, ch_b}; mix_r <= {1'b0, ch_c, 1'b0} + {2'b00, ch_b}; end
	endcase
end
// (0-765: to signed 16 bits, silence at 0)
wire [15:0] m_l = {1'b0, mix_l, 5'd0} - 16'd8192;
wire [15:0] m_r = {1'b0, mix_r, 5'd0} - 16'd8192;
wire [16:0] m_sum = {m_l[15], m_l} + {m_r[15], m_r};
reg signed [15:0] s_l = 0, s_r = 0;
always @(posedge clk_sys) begin
	s_l <= mono ? m_sum[16:1] : m_l;
	s_r <= mono ? m_sum[16:1] : m_r;
end
reg [1:0] lp_div = 0;
always @(posedge clk_sys) lp_div <= lp_div + 1'd1;
lowpass_gx lp_l (.clk(clk_sys), .ce(lp_div == 0), .mode(lp_mode), .x(s_l), .y(pcm_l));
lowpass_gx lp_r (.clk(clk_sys), .ce(lp_div == 0), .mode(lp_mode), .x(s_r), .y(pcm_r));
sigma_delta2 dac_l (.clk(clk_sys), .din(pcm_l), .dout(audio_l));
sigma_delta2 dac_r (.clk(clk_sys), .din(pcm_r), .dout(audio_r));

// a sample for HDMI about every 48 kHz
reg [10:0] snd_div = 0;
always @(posedge clk_sys) begin
	pcm_ce  <= snd_div == 11'd1342;
	snd_div <= (snd_div == 11'd1342) ? 11'd0 : snd_div + 1'd1;
end

assign core_status  = {16'd0, paused, 14'd0, unlocked};
assign core_status2 = {21'd0, locked_sys, vid_lines};

// ------------------------------------------------------------------ SRAM
// Four steps a slot pair, on clk_sys: slot B (the control CPU's host port:
// loading the cartridge) steps 0-1, slot A (the CPU's cartridge reads)
// steps 2-3.  Each access has its address for two steps (31 ns); a
// write's WE is low from the middle of the first step to the middle of the
// second; OE goes low half a step after the address; the data is taken at
// the end of the second step.
reg  [1:0] ph = 0;
always @(posedge clk_sys) ph <= ph + 1'd1;

// ---- slot B's request: the frame buffer (0.4: first), else the host port
reg         host_pend = 0;
reg         dl_req_d = 0;
reg         host_rd = 0;
reg         b_go = 0, b_we = 0, b_fb = 0;
reg  [20:0] b_addr = 0;
reg  [15:0] b_data = 0;
reg   [3:0] b_wait = 0;
wire [15:0] b_q;
always @(posedge clk_sys) begin
	dl_req_d <= dl_req_t;
	fb_ack   <= 0;
	if (dl_req_t != dl_req_d) begin host_pend <= 1; host_rd <= dl_rd; end
	if (ph == 2'd3) b_go <= 0;
	if (ph == 2'd3 && fb_req && !fb_ack) begin
		b_go   <= 1;
		b_fb   <= 1;
		b_we   <= fb_we;
		b_addr <= fb_addr;
		b_data <= fb_wd;
		fb_ack <= 1;
	end
	else if (ph == 2'd3 && b_wait == 0 && host_pend) begin
		host_pend <= 0;
		b_go   <= 1;
		b_fb   <= 0;
		b_we   <= ~host_rd;
		b_addr <= dl_addr;
		b_data <= dl_data;
		if (host_rd) b_wait <= 4'd8;
		else dl_ack_t <= ~dl_ack_t;
	end
	if (b_wait != 0) begin
		b_wait <= b_wait - 1'd1;
		if (b_wait == 4'd1) begin dl_q <= b_q; dl_ack_t <= ~dl_ack_t; end
	end
end

// ---- the sequencer
reg        sa_rd = 0, sb_rd = 0, sb_we = 0, sb_fb = 0;
(* IOB = "TRUE" *) reg [15:0] din_r = 0;
reg [15:0] a_qm = 0, b_qm = 0;
reg        a_hi = 0, a_hi_q = 0;
always @(posedge clk_sys) begin
	din_r <= sram_din;
	fb_rvalid <= 0;
	case (ph)
		2'd3: begin                       // (the edge that begins step 0) slot B starts
			sram_a    <= b_addr;
			sb_we     <= b_go & b_we;
			sb_rd     <= b_go & ~b_we;
			sb_fb     <= b_go & b_fb & ~b_we;
			sram_ub_n <= 1'b0;
			sram_lb_n <= 1'b0;
			sram_dout <= b_data;
			sram_dout_en <= {16{b_go & b_we}};
		end
		2'd0: ;
		2'd1: begin                       // (begins step 2) slot A starts; slot B's word is on the pins
			sram_a    <= {2'b00, rom_a[18:1]};
			a_hi      <= rom_a[0];
			sa_rd     <= 1;
			sram_dout_en <= 16'd0;
		end
		2'd2: begin
			if (sb_rd) b_qm <= din_r;
			fb_rvalid <= sb_fb;
			sb_rd <= 0;
			sb_fb <= 0;
		end
	endcase
	if (ph == 2'd0 && sa_rd) begin a_qm <= din_r; a_hi_q <= a_hi; sa_rd <= 0; end
end
always @(negedge clk_sys) begin
	case (ph)
		2'd0: begin sram_we_n <= ~sb_we; sram_oe_n <= sb_we; end   // (in step 0: slot B)
		2'd1: sram_we_n <= 1'b1;
		2'd2: sram_oe_n <= 1'b0;                                   // (in step 2: slot A, a read)
		2'd3: sram_we_n <= 1'b1;
	endcase
end
reg [7:0] rom_q_r = 0;
always @(posedge clk_sys) rom_q_r <= a_hi_q ? a_qm[15:8] : a_qm[7:0];
assign rom_q = rom_q_r;
assign b_q = b_qm;
assign fb_rdata = b_qm;

endmodule

// One-pole low-pass (NEXT7800's lowpass_a78, run on a clock enable): at
// 16.1 MHz b = 2 puts the pole at 20 kHz, b = 1 at 10 kHz.
(* use_dsp = "yes" *)
module lowpass_gx
(
	input                    clk,
	input                    ce,
	input             [1:0]  mode,     // 0 off, 1 light, 2 strong
	input      signed [15:0] x,
	output reg signed [15:0] y = 0
);
reg  signed [24:0] acc = 0;
wire signed [16:0] d = $signed({x[15], x}) - $signed(acc[24:8]);
always @(posedge clk) begin
	if (ce) acc <= acc + d * $signed({1'b0, mode[0], ~mode[0]});
	y   <= mode != 0 ? acc[23:8] : x;
end
endmodule

// Start, held back a little (NEXT7800's): through when held T without Z;
// a shorter press (no Z) goes through for T when let go
module start_gate #(parameter [22:0] T = 23'd6444755)   // 0.1 s at 64.45 MHz
(
	input      clk,
	input      start,
	input      z,
	output reg out = 0
);
reg [22:0] held = 0, pulse = 0;
reg        zs = 0, was = 0;
always @(posedge clk) begin
	was <= start;
	if (start) begin
		if (z) zs <= 1;
		if (held != T) held <= held + 1'd1;
	end
	else begin
		if (was && !zs && held != T) pulse <= T;
		held <= 0;
		zs   <= 0;
	end
	if (pulse != 0) pulse <= pulse - 1'd1;
	out <= (start && held == T && !zs && !z) || pulse != 0;
end
endmodule
