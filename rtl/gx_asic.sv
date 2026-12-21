// NEXTGX4000: the Amstrad Plus / GX4000 ASIC's own parts, beside MiSTer's
// CPC gate array (GA40010) and CRTC (UM6845R).  Written for NEXTGX4000 from
// the CPCWiki "Arnold V Specs Revised" (the Plus's hardware documentation).
//
//   - lock / unlock: the 17-byte sequence written to the CRTC's select port
//   - RMR2 (the low ROM's page and place, the register page at &4000) and
//     the Plus's ROM select (&DFxx): pages 0-31 of the cartridge
//   - the register page (&4000-&7FFF): sprite pixels (&4000), sprite
//     positions and sizes (&6000), the 32-colour 12-bit palette (&6400),
//     PRI, SPLT, SSA, SSCR, IVR (&6800-&6805), the analogue inputs
//     (&6808-&680F), the three DMA channels and DCSR (&6C00-&6C0F)
//   - 16 hardware sprites, 16x16 4-bit pixels, x1/x2/x4 each way, drawn
//     into a line buffer a line ahead of the picture
//   - the raster interrupt (PRI) and its IM 2 vector, split screen (SPLT,
//     SSA), soft scroll (SSCR) and the border extended over 16 pixels
//   - DMA sound: three channels running lists of PSG writes, one
//     instruction each a line
//
// Not done (yet): the ASIC's own CRTC differences (type 3: the CRTC here is
// MiSTer's type 1), the 6128 Plus's printer port, the analogue port's
// buttons as separate inputs.
//
// GPL-3.0 (NEXTGX4000, Tyke / Retro Port Lab)

module gx_asic
(
	input             clk,
	input             reset,
	input             ce_16,         // the pixel clock (16 MHz, a hi-res pixel)

	// the CPU's bus
	input      [15:0] A,
	input       [7:0] D,
	input             mem_rd,
	input             mem_wr,
	input             io_wr,
	input             m1,
	input             iorq,
	output reg  [7:0] dout = 8'hFF,  // a read of the register page, or the interrupt vector
	output            dout_en,

	// memory map
	input       [1:0] romcfg,        // the gate array's {upper ROM off, lower ROM off}
	output            map_asic,      // the CPU's address is the register page
	output            map_rom,       // ... a cartridge page (a read)
	output      [4:0] rom_page,
	output            unlocked,

	// CRTC
	input             hsync,
	input       [6:0] vc,
	input       [4:0] rc,
	input             in_adj,
	input             frame_start,
	input             line_end,      // the CRTC's line ends (it loads SSA here when split is up)
	output reg        split = 0,
	output     [13:0] split_addr,
	output      [2:0] vscroll,

	// interrupts
	input             ga_int_n,
	output            int_n,

	// the gate array's pixels and ink writes
	input             inkw,
	input       [4:0] inkw_idx,
	input       [4:0] inkw_col,
	input       [4:0] pen,
	input             pen_ink,
	input             pen_blank,
	output reg [11:0] rgb = 0,       // {R, G, B}, 4 bits each
	output reg        pix_blank = 1,
	output reg        pix_ink = 0,

	// DMA's reads of the RAM (16-bit words, the base 64 KB)
	output reg        dma_rd = 0,
	output reg [14:0] dma_addr = 0,
	input      [15:0] dma_q,         // the word, two clocks after dma_rd

	// DMA's writes to the PSG
	output reg        psg_we = 0,
	output reg  [3:0] psg_reg = 0,
	output reg  [7:0] psg_data = 0,

	// the analogue port: 8 x 6 bits (ADC0 = [5:0])
	input      [47:0] adc,
	input             im2          // (0.9) the Z80 is in IM 2
);

// ------------------------------------------------------------------ bus strobes
reg io_wr_d = 0, mem_wr_d = 0, ack_d = 0;
always @(posedge clk) begin io_wr_d <= io_wr; mem_wr_d <= mem_wr; ack_d <= m1 & iorq; end
wire io_wr_p  = io_wr & ~io_wr_d;
wire mem_wr_p = mem_wr & ~mem_wr_d;
wire ack      = m1 & iorq;
wire ack_p    = ack & ~ack_d;

// ------------------------------------------------------------------ lock / unlock
// Written to &BCxx: a non-zero byte, 0, then FF 77 B3 51 A8 D4 62 39 9C 46
// 2B 15 8A, then CD EE unlocks; anything but CD after 8A locks.
function [7:0] seq_byte(input [3:0] i);
	case (i)
		4'd0:  seq_byte = 8'hFF; 4'd1:  seq_byte = 8'h77; 4'd2:  seq_byte = 8'hB3; 4'd3:  seq_byte = 8'h51;
		4'd4:  seq_byte = 8'hA8; 4'd5:  seq_byte = 8'hD4; 4'd6:  seq_byte = 8'h62; 4'd7:  seq_byte = 8'h39;
		4'd8:  seq_byte = 8'h9C; 4'd9:  seq_byte = 8'h46; 4'd10: seq_byte = 8'h2B; 4'd11: seq_byte = 8'h15;
		default: seq_byte = 8'h8A;
	endcase
endfunction
reg  [4:0] lk_st = 0;        // 0 idle, 1 a non-zero byte, 2-14 in FF..8A, 15 after 8A, 16 after CD
reg        unl = 0;
reg  [7:0] lk_prev = 0;
wire       crtc_sel_wr = io_wr_p & ~A[14] & ~A[9] & ~A[8];
always @(posedge clk) begin
	if (reset) begin lk_st <= 0; unl <= 0; end
	else if (crtc_sel_wr) begin
		lk_prev <= D;
		if (lk_st >= 5'd2 && lk_st <= 5'd14 && D == seq_byte(lk_st[3:0] - 4'd2)) lk_st <= lk_st + 1'd1;
		// (0.5) more zeros before the FF keep the sequence going (Switchblade
		// sends FF 00 00 FF 77 ...)
		else if (lk_st == 5'd2 && D == 8'h00) lk_st <= 5'd2;
		else if (lk_st == 5'd15) begin
			if (D == 8'hCD) lk_st <= 5'd16;
			else begin unl <= 0; lk_st <= D != 0 ? 5'd1 : 5'd0; end
		end
		else if (lk_st == 5'd16) begin
			if (D == 8'hEE) unl <= 1;
			lk_st <= D != 0 ? 5'd1 : 5'd0;
		end
		else if (D == 8'h00 && lk_prev != 8'h00) lk_st <= 5'd2;
		else lk_st <= D != 0 ? 5'd1 : 5'd0;
	end
end
assign unlocked = unl;

// ------------------------------------------------------------------ RMR2, ROM select, memory map
reg [4:0] rmr2 = 0;          // [4:3] the low ROM's place, [2:0] its page
reg [7:0] romsel = 0;
always @(posedge clk) begin
	if (reset) begin rmr2 <= 0; romsel <= 0; end
	else if (io_wr_p) begin
		if (~A[15] & A[14] & D[7:5] == 3'b101 & unl) rmr2 <= D[4:0];
		if (~A[13]) romsel <= D;
	end
end

wire       lo_here = rmr2[4:3] == 2'd1 ? A[15:14] == 2'd1 :
                     rmr2[4:3] == 2'd2 ? A[15:14] == 2'd2 : A[15:14] == 2'd0;
wire       lo_rom  = ~romcfg[0] & lo_here;
wire       hi_rom  = ~romcfg[1] & A[15:14] == 2'd3;
assign map_asic = rmr2[4:3] == 2'd3 && A[15:14] == 2'd1;
assign map_rom  = ~map_asic & (lo_rom | hi_rom);
// (the GX4000's upper ROM: any value below 128 gives page 1, as the GX4000
// has no disc page 3; 128-255 the cartridge's pages 0-31)
wire [4:0] hi_page = romsel[7] ? romsel[4:0] : 5'd1;
assign rom_page = lo_rom ? {2'b00, rmr2[2:0]} : hi_page;

// ------------------------------------------------------------------ the register page
wire       asic_wr = mem_wr_p & map_asic;
wire       asic_wr_l = mem_wr & map_asic;      // (the level: for the RAMs)

// sprite pixels, &4000-&4FFF: {sprite, row, column}, the low nibble
reg  [3:0] spr_ram [0:4095];
reg  [3:0] spr_q_cpu = 0;
wire       spr_cpu = A[13:12] == 2'b00;        // &4000-&4FFF
always @(posedge clk) begin
	if (asic_wr_l & spr_cpu) spr_ram[A[11:0]] <= D[3:0];
	spr_q_cpu <= spr_ram[A[11:0]];
end
// (the sprite engine's port, below)
reg [11:0] spr_ra = 0;
reg  [3:0] spr_rq = 0;
always @(posedge clk) spr_rq <= spr_ram[spr_ra];

// sprite positions and sizes, &6000-&607F (8 bytes a sprite)
reg  [9:0] spx [0:15];
reg  [8:0] spy [0:15];
reg  [3:0] spm [0:15];       // [3:2] x, [1:0] y: 0 off, 1 x1, 2 x2, 3 x4
initial for (int k = 0; k < 16; k = k + 1) begin spx[k] = 0; spy[k] = 0; spm[k] = 0; end
wire       regs_hi = A[13:12] == 2'b10;        // &6000-&6FFF
wire [1:0] reg_blk = A[11:10];                 // &6000, &6400, &6800, &6C00
always @(posedge clk) begin
	if (reset) for (int k = 0; k < 16; k = k + 1) spm[k] <= 0;
	else if (asic_wr & regs_hi & reg_blk == 2'd0 & ~A[7]) begin
		case (A[2:0])
			3'd0: spx[A[6:3]][7:0] <= D;
			3'd1: spx[A[6:3]][9:8] <= D[1:0];
			3'd2: spy[A[6:3]][7:0] <= D;
			3'd3: spy[A[6:3]][8]   <= D[0];
			default: spm[A[6:3]] <= D[3:0];
		endcase
	end
end

// the palette, &6400-&643F: 0-15 the pens, 16 the border, 17-31 sprite
// colours 1-15; {R, B} then {0, G}
reg  [3:0] pal_r [0:31];
reg  [3:0] pal_g [0:31];
reg  [3:0] pal_b [0:31];
initial for (int k = 0; k < 32; k = k + 1) begin pal_r[k] = 0; pal_g[k] = 0; pal_b[k] = 0; end
// (a colour set the CPC's way, through the gate array: the hardware
// colour's levels as the gate array's own RGB decoder gives them, 0, 6 or F)
function [11:0] hw2rgb(input [4:0] c);
	reg r_oe_n, r, g_oe_n, g, b_oe_n, b;
	begin
		b_oe_n = ~((c[1] | c[2]) & (c[3] | c[4]));  b = c[0];
		g_oe_n = (c[1] & c[2]) | ~(c[1] | c[2] | c[3] | c[4]);  g = (~c[2] & c[0]) | c[1];
		r_oe_n = ~(c[1] | c[2] | c[3] | c[4]) | (c[3] & c[4]);  r = (c[0] & ~c[4]) | c[3];
		hw2rgb = { r_oe_n ? 4'h6 : r ? 4'hF : 4'h0,
		           g_oe_n ? 4'h6 : g ? 4'hF : 4'h0,
		           b_oe_n ? 4'h6 : b ? 4'hF : 4'h0 };
	end
endfunction
wire [11:0] inkw_rgb = hw2rgb(inkw_col);
always @(posedge clk) begin
	if (asic_wr & regs_hi & reg_blk == 2'd1 & ~A[7] & ~A[6]) begin
		if (~A[0]) begin pal_r[A[5:1]] <= D[7:4]; pal_b[A[5:1]] <= D[3:0]; end
		else pal_g[A[5:1]] <= D[3:0];
	end
	else if (inkw) begin
		pal_r[inkw_idx] <= inkw_rgb[11:8];
		pal_g[inkw_idx] <= inkw_rgb[7:4];
		pal_b[inkw_idx] <= inkw_rgb[3:0];
	end
end

// PRI, SPLT, SSA, SSCR, IVR (&6800-&6805)
reg  [7:0] pri = 0, splt = 0, sscr = 0, ivr = 8'h01;
reg [13:0] ssa = 0;
always @(posedge clk) begin
	if (reset) begin pri <= 0; splt <= 0; sscr <= 0; ivr <= 8'h01; end
	else if (asic_wr & regs_hi & reg_blk == 2'd2 & A[9:3] == 7'd0) begin
		case (A[2:0])
			3'd0: pri  <= D;
			3'd1: splt <= D;
			3'd2: ssa[13:8] <= D[5:0];
			3'd3: ssa[7:0]  <= D;
			3'd4: sscr <= D;
			3'd5: ivr  <= D;
			default: ;
		endcase
	end
end
assign split_addr = ssa;
assign vscroll    = sscr[6:4];

// DMA's registers (&6C00-&6C0B: SAR low, high, PPR, - for channels 0-2;
// &6C0F DCSR) live with the engine, below
reg [15:0] sar [0:2];
reg  [7:0] ppr [0:2];
reg  [2:0] dma_en = 0;       // DCSR [2:0]
reg  [2:0] dma_int = 0;      // channel 0-2's interrupt (DCSR [6:4]: [6] channel 0)
reg        rast_int = 0;     // DCSR [7]
initial for (int k = 0; k < 3; k = k + 1) begin sar[k] = 0; ppr[k] = 0; end
wire       dma_reg_wr = asic_wr & regs_hi & reg_blk == 2'd3 & A[9:4] == 6'd0;

// reads
wire [6:0] dsel = A[6:0];
always @(posedge clk) begin
	// (0.5) the vector only for the ASIC's own interrupts; the gate array's
	// leaves the bus floating (FF: RST 38 in IM 0, as Pro Tennis Tour runs
	// before it sets IM 1; 0.4 gave 06, an LD B,n)
	// (0.9) in IM 2 the vector for every interrupt, the gate array's too:
	// it is part of the raster interrupt (bits 2-1 = 11), as the Arnold V
	// specs and CPCWiki's "Plus Vectored Interrupt Bug" say; 0.5 gave FF
	// for the gate array's, so an IM 2 game (Sonic, Robocop 2's title)
	// jumped through the wrong word.  In IM 0 / IM 1: FF (RST 38), which
	// Pro Tennis Tour (IM 0) needs.
	if (ack) dout <= im2 ? {ivr[7:3], ack_src, 1'b0} : 8'hFF;
	else if (spr_cpu) dout <= {4'h0, spr_q_cpu};
	else if (regs_hi) begin
		case (reg_blk)
			2'd0: case (A[2:0])
				3'd0: dout <= spx[A[6:3]][7:0];
				3'd1: dout <= {6'd0, spx[A[6:3]][9:8]};
				3'd2: dout <= spy[A[6:3]][7:0];
				3'd3: dout <= {7'd0, spy[A[6:3]][8]};
				default: dout <= 8'hFF;
			endcase
			2'd1: dout <= A[0] ? {4'h0, pal_g[A[5:1]]} : {pal_r[A[5:1]], pal_b[A[5:1]]};
			2'd2: dout <= (A[9:3] == 7'd1) ? {2'b00, adc[A[2:0] * 6 +: 6]} : 8'hFF;
			default: dout <= (A[9:0] == 10'h00F) ? {rast_ack, dma_int[0], dma_int[1], dma_int[2], 1'b0, dma_en} : 8'hFF;
		endcase
	end
	else dout <= 8'hFF;
end
// (the vector, IM 2: [2:1] 00 DMA channel 2, 01 channel 1, 10 channel 0,
// 11 the raster interrupt; the raster first, then 2, 1, 0)
reg  [1:0] ack_src = 2'd3;
// (0.13) DCSR bit 7: the last interrupt acknowledged was the raster one (PRI's
// or the 52-line one); a DMA one clears it.  Handlers read it to tell the
// two apart (World of Sports: 0.12 and before read 0 and never scanned the
// pads).  As MAME.
reg        rast_ack = 0;
assign dout_en = ack | (mem_rd & map_asic);

// ------------------------------------------------------------------ the line: counters, raster interrupt, split
reg        hs_d = 0;
always @(posedge clk) hs_d <= hsync;
wire       hs_rise = hsync & ~hs_d;
wire       hs_fall = ~hsync & hs_d;
wire [7:0] vcrc = {vc[4:0], rc[2:0]};
reg  [8:0] vline = 0;        // the frame's line (0 at its start)
reg  [8:0] vtotal = 9'd312;  // lines in the last frame
always @(posedge clk) begin
	if (frame_start) begin
		if (vline > 9'd100) vtotal <= vline + 1'd1;
		vline <= 0;
	end
	else if (hs_rise) vline <= vline + 1'd1;
	// split: SPLT's line, at the end of its HSYNC; the CRTC takes SSA at
	// the line's end, so the next line shows it
	if (reset) split <= 0;
	else if (hs_fall & splt != 0 & vcrc == splt & ~in_adj) split <= 1;
	else if (line_end) split <= 0;
end

// raster interrupt: PRI's line, at the end of its HSYNC, not in R5's lines
always @(posedge clk) begin
	if (reset) rast_int <= 0;
	else begin
		if (hs_fall & pri != 0 & vcrc == pri & ~in_adj) rast_int <= 1;
		if (ack_p) rast_int <= 0;          // (the raster interrupt is always the one acknowledged first)
	end
end

// ------------------------------------------------------------------ interrupts and their acknowledge
always @(posedge clk) begin
	if (ack_p) begin
		ack_src  <= rast_int ? 2'd3 : dma_int[2] ? 2'd0 : dma_int[1] ? 2'd1 : dma_int[0] ? 2'd2 : 2'd3;
		rast_ack <= rast_int | ~|dma_int;
	end
end
assign int_n = ~(rast_int | |dma_int) & (pri == 0 ? ga_int_n : 1'b1);

// ------------------------------------------------------------------ DMA
// At each HSYNC, each channel that is on runs one instruction (or counts
// down its pause): LOAD 0RDD, PAUSE 1NNN, REPEAT 2NNN, control 4xxx
// (bit 0 LOOP, bit 4 INT, bit 5 STOP; 4000 NOP).
reg [11:0] pause_n [0:2];
reg  [7:0] pre_n   [0:2];
reg [11:0] loop_n  [0:2];
reg [15:0] loop_a  [0:2];
initial for (int k = 0; k < 3; k = k + 1) begin pause_n[k] = 0; pre_n[k] = 0; loop_n[k] = 0; loop_a[k] = 0; end
reg  [1:0] dch = 0;
reg  [2:0] dst = 0;          // 0 idle, 1 a channel, 2-3 waiting for the word, 4 run it
reg [15:0] w = 0;
always @(posedge clk) begin
	dma_rd <= 0;
	psg_we <= 0;
	if (reset) begin
		dma_en <= 0; dma_int <= 0; dst <= 0;
	end
	else begin
		// the CPU's writes (registers; DCSR: the enables, and 1s clear interrupts)
		if (dma_reg_wr) begin
			if (A[3:0] == 4'hF) begin
				dma_en  <= D[2:0];
				dma_int <= dma_int & ~{D[4], D[5], D[6]};
			end
			else if (A[3:2] != 2'd3) begin
				case (A[1:0])
					2'd0: sar[A[3:2]][7:0]  <= {D[7:1], 1'b0};
					2'd1: sar[A[3:2]][15:8] <= D;
					2'd2: begin ppr[A[3:2]] <= D; end
					default: ;
				endcase
			end
		end
		// acknowledge clears the DMA interrupt it was for, if IVR [0] is 0
		if (ack_p && !rast_int && !ivr[0]) begin
			if (dma_int[2]) dma_int[2] <= 0;
			else if (dma_int[1]) dma_int[1] <= 0;
			else if (dma_int[0]) dma_int[0] <= 0;
		end

		case (dst)
			3'd0: if (hs_rise) begin dch <= 0; dst <= 3'd1; end
			3'd1: begin
				if (dch == 2'd3) dst <= 0;
				else if (!dma_en[dch]) dch <= dch + 1'd1;
				// (0.10) PAUSE n: the next instruction runs n x (prescaler + 1)
				// lines after the PAUSE's own line, so the pause's last line
				// runs it (0.9 waited one line more: Sonic's title, which
				// splits the screen every 8 lines from a DMA PAUSE 7 / INT
				// loop, got its split every 9 and showed rows from the
				// wrong place)
				else if (pause_n[dch] != 0 && !(pre_n[dch] == 0 && pause_n[dch] == 12'd1)) begin
					if (pre_n[dch] == 0) begin pre_n[dch] <= ppr[dch]; pause_n[dch] <= pause_n[dch] - 1'd1; end
					else pre_n[dch] <= pre_n[dch] - 1'd1;
					dch <= dch + 1'd1;
				end
				else begin
					pause_n[dch] <= 0;
					dma_rd   <= 1;
					dma_addr <= sar[dch][15:1];
					dst      <= 3'd2;
				end
			end
			3'd2: dst <= 3'd3;
			3'd3: begin w <= dma_q; dst <= 3'd4; end
			3'd4: begin : run
				reg [15:0] nxt;
				nxt = sar[dch] + 16'd2;
				case (w[15:12])
					4'h0: begin psg_we <= 1; psg_reg <= w[11:8]; psg_data <= w[7:0]; sar[dch] <= nxt; end
					4'h1: begin
						if (w[11:0] != 0) begin pause_n[dch] <= w[11:0]; pre_n[dch] <= ppr[dch]; end
						sar[dch] <= nxt;
					end
					4'h2: begin loop_n[dch] <= w[11:0]; loop_a[dch] <= nxt; sar[dch] <= nxt; end
					4'h4, 4'h5, 4'h6, 4'h7: begin
						if (w[0] && loop_n[dch] != 0) begin loop_n[dch] <= loop_n[dch] - 1'd1; sar[dch] <= loop_a[dch]; end
						else sar[dch] <= nxt;
						if (w[4]) dma_int[dch] <= 1;
						if (w[5]) dma_en[dch] <= 0;
					end
					default: sar[dch] <= nxt;
				endcase
				dch <= dch + 1'd1;
				dst <= 3'd1;
			end
			default: dst <= 0;
		endcase
	end
end

// ------------------------------------------------------------------ sprites: the line buffer
// Two lines of 1024 pixels (screen x -256..767 at 0..1023), 4 bits each:
// one is shown while the next is drawn.  At HSYNC the drawn one is shown
// (the line that comes next) and the engine clears the other and draws
// the line after next into it, sprite 15 first so that sprite 0 is on top.
reg  [3:0] lb [0:2047];
reg        lb_bank = 0;                 // the bank being shown
reg [10:0] lb_wa = 0;
reg  [3:0] lb_wd = 0;
reg        lb_we = 0;
reg  [9:0] lb_ra = 0;
reg  [3:0] lb_q = 0;
always @(posedge clk) begin
	if (lb_we) lb[lb_wa] <= lb_wd;
	lb_q <= lb[{lb_bank, lb_ra}];
end

// the engine
reg  [2:0] sp_st = 0;        // 0 idle, 1 clear, 2 next sprite, 3 read a pixel, 4 wait, 5 write it
reg  [9:0] clr = 0;
reg  [4:0] sp_n = 0;         // the sprite (counts down), 16 done
reg  [3:0] sp_col = 0;
reg  [3:0] sp_row = 0;
reg  [1:0] sp_k = 0;         // the copy of a magnified pixel
reg [10:0] sp_x = 0;         // where the pixel goes (buffer index, may be outside 0-1023: not drawn)
reg  [8:0] ty = 0;           // the line being drawn
wire [1:0] mx  = spm[sp_n[3:0]][3:2];
wire [1:0] my  = spm[sp_n[3:0]][1:0];
wire [9:0] dy  = {1'b0, ty} - {spy[sp_n[3:0]][8], spy[sp_n[3:0]]};    // the line within the sprite
wire [1:0] ysh = my == 2'd3 ? 2'd2 : my == 2'd2 ? 2'd1 : 2'd0;
wire [9:0] dy_sh = dy >> ysh;
wire       on_line = mx != 0 && my != 0 && dy[9:0] < (10'd16 << ysh);
wire [1:0] kmax = mx == 2'd3 ? 2'd3 : mx == 2'd2 ? 2'd1 : 2'd0;
// the sprite's x: 0-767 as it is, 768-1023 are -256..-1
wire [10:0] sx0 = {1'b0, spx[sp_n[3:0]]} + 11'd256 - (spx[sp_n[3:0]] >= 10'd768 ? 11'd1024 : 11'd0);
always @(posedge clk) begin
	lb_we <= 0;
	if (reset) sp_st <= 0;
	else if (hs_rise) begin
		lb_bank <= ~lb_bank;
		ty      <= (vline + 9'd2 >= vtotal) ? vline + 9'd2 - vtotal : vline + 9'd2;
		clr     <= 0;
		sp_st   <= 3'd1;
	end
	else case (sp_st)
		3'd1: begin                                   // clear the bank to be drawn
			lb_we <= 1; lb_wa <= {~lb_bank, clr}; lb_wd <= 0;
			clr <= clr + 1'd1;
			if (clr == 10'd1023) begin sp_n <= 5'd15; sp_st <= 3'd2; end
		end
		3'd2: begin                                   // the next sprite on this line
			if (sp_n[4]) sp_st <= 0;
			else if (on_line) begin
				sp_row <= dy_sh[3:0];
				sp_col <= 0;
				sp_x   <= sx0;
				sp_st  <= 3'd3;
			end
			else sp_n <= sp_n - 1'd1;
		end
		3'd3: begin spr_ra <= {sp_n[3:0], sp_row, sp_col}; sp_k <= 0; sp_st <= 3'd4; end
		3'd4: sp_st <= 3'd5;
		3'd5: begin                                   // the pixel, once or magnified
			if (spr_rq != 0 && !sp_x[10]) begin lb_we <= 1; lb_wa <= {~lb_bank, sp_x[9:0]}; lb_wd <= spr_rq; end
			sp_x <= sp_x + 1'd1;
			if (sp_k == kmax) begin
				if (sp_col == 4'd15) begin sp_n <= sp_n - 1'd1; sp_st <= 3'd2; end
				else begin sp_col <= sp_col + 1'd1; sp_st <= 3'd3; end
			end
			else sp_k <= sp_k + 1'd1;
		end
		default: sp_st <= 0;
	endcase
end

// ------------------------------------------------------------------ the pixel
// (a pixel a hi-res pixel: ce_16).  Stage 0: the gate array's pen; the
// soft scroll's delay; the line buffer is read at the pixel's x.  Stage 1:
// the colour: the border (the gate array's, or SSCR's extended one) first,
// then a sprite, then the screen.
reg  [4:0] dly [0:15];
initial for (int k = 0; k < 16; k = k + 1) dly[k] = 5'd16;
reg  [9:0] inkx = 0;
reg        ink_p = 0;
reg  [4:0] pen1 = 0;
reg        ink1 = 0, blank1 = 1, ext1 = 0, in1 = 0;
wire [4:0] pen_s = sscr[3:0] == 0 ? pen : dly[sscr[3:0] - 1'd1];
wire [9:0] inkx_n = (pen_ink & ink_p) ? inkx + 1'd1 : 10'd0;
always @(posedge clk) if (ce_16) begin
	dly[0] <= pen;
	for (int k = 1; k < 16; k = k + 1) dly[k] <= dly[k - 1];
	ink_p  <= pen_ink;
	inkx   <= inkx_n;
	lb_ra  <= inkx_n + 10'd256;
	in1    <= inkx_n < 10'd768;
	pen1   <= pen_s;
	ink1   <= pen_ink;
	blank1 <= pen_blank;
	ext1   <= sscr[7] && inkx_n < 10'd16;
end
wire [4:0] pidx = (!ink1 || ext1) ? 5'd16 : (in1 && lb_q != 0) ? {1'b1, lb_q} : (pen1 == 5'd16 ? 5'd16 : pen1);
always @(posedge clk) if (ce_16) begin
	rgb       <= blank1 ? 12'd0 : {pal_r[pidx], pal_g[pidx], pal_b[pidx]};
	pix_blank <= blank1;
	pix_ink   <= ink1;
end

endmodule
