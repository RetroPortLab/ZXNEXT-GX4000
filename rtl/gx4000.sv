// NEXTGX4000: the Amstrad GX4000 (a CPC Plus with no keyboard, disc or
// tape: the cartridge is all there is).  MiSTer's Amstrad_motherboard.v
// (Sorgelig, gyurco; GPL) made over:
//
//   - the gate array gives each pixel's pen; the Plus ASIC (gx_asic.sv)
//     turns it into a 12-bit colour, with its sprites over it
//   - the memory map is the Plus's: 64 KB of RAM (block RAM here), the
//     cartridge's pages (RMR2 and the ROM select), the ASIC's register page
//   - the CRTC takes the ASIC's split screen, vertical soft scroll and the
//     light gun (its light pen input, R16/R17)
//   - the PSG takes the ASIC's DMA writes
//   - no keyboard: the PPI's port C row 9 / row 6 read the two pads (fire
//     2 on row 9 is the Trojan Light Phazer's trigger too)
//
// GPL-3.0

module gx4000
(
	input         clk,           // clk_sys, 64.45 MHz (four clocks a hi-res pixel)
	input         ce_16,
	input         reset,

	// pads: [0] up [1] down [2] left [3] right [4] fire 1 [5] fire 2
	input   [5:0] joy1,
	input   [5:0] joy2,
	input  [79:0] keys,          // (0.6) the CPC's keyboard matrix, 1 pressed (cpc_keys.sv)
	input  [47:0] adc,           // the analogue port, 8 x 6 bits
	input         lpen,          // the light gun's sensor

	// the cartridge (read through the SRAM's slot A)
	output [18:0] rom_a,         // page x 16 KB + offset
	output        rom_sel,       // the CPU's address is a cartridge page now
	input   [7:0] rom_q,

	// video (one pixel a ce_16)
	output [11:0] rgb,
	output        pix_blank,
	output        pix_ink,
	output        hsync,
	output        vsync,

	// sound: the PSG's three voices
	output  [7:0] ch_a,
	output  [7:0] ch_b,
	output  [7:0] ch_c,

	output        unlocked
);

wire [15:0] A;
wire  [7:0] D;
wire RD_n, WR_n, MREQ_n, IORQ_n, RFSH_n, M1_n;

wire io_rd  = ~(RD_n | IORQ_n) & MREQ_n;   // (0.3: not in the T80's first fetch, which has IORQ low too)
wire io_wr  = ~(WR_n | IORQ_n) & MREQ_n;
wire mem_rd = ~(RD_n | MREQ_n);
wire mem_wr = ~(WR_n | MREQ_n);

// ------------------------------------------------------------------ CPU
wire  [7:0] crtc_dout, ppi_dout, asic_dout;
wire        asic_dout_en;
wire        map_asic, map_rom;
wire  [4:0] rom_page;
reg   [7:0] ram_q;
wire  [7:0] mem_q = asic_dout_en ? asic_dout : map_rom ? rom_q : ram_q;
// (0.3) an interrupt acknowledge is M1 with IORQ and without MREQ: the
// T80's first fetch after reset has M1, MREQ and IORQ all low, and 0.2 took
// it for an acknowledge, gave the ASIC's vector as the opcode, and the
// cartridge's first instruction (its JP to the start) was lost
wire        int_ack = ~M1_n & ~IORQ_n & MREQ_n;
// (0.9) the Z80's interrupt mode (T80's REG[209:208], IStatus: 10 = IM 2):
// the ASIC puts its vector on the bus only in IM 2 (below)
wire [211:0] cpu_reg;
wire        cpu_im2 = cpu_reg[209:208] == 2'b10;
wire  [7:0] cpu_din = (io_rd ? (crtc_dout & ppi_dout) : 8'hFF) & ((mem_rd | int_ack) ? mem_q : 8'hFF);
wire        int_n;
wire        phi_en_p, phi_en_n, ready;

T80pa CPU
(
	// (the VHDL entity's port names, exactly: Vivado matches a SystemVerilog
	// instance's names to VHDL ports by case, and 0.1's lower-case ones were
	// all left unconnected: no CPU, no picture)
	.RESET_n(~reset),
	.CLK(clk),
	.CEN_p(phi_en_p),
	.CEN_n(phi_en_n),
	.A(A),
	.DO(D),
	.DI(cpu_din),
	.RD_n(RD_n),
	.WR_n(WR_n),
	.IORQ_n(IORQ_n),
	.MREQ_n(MREQ_n),
	.M1_n(M1_n),
	.RFSH_n(RFSH_n),
	.HALT_n(),
	.BUSAK_n(),
	.BUSRQ_n(1'b1),
	.INT_n(int_n),
	.NMI_n(1'b1),
	.WAIT_n(ready | (IORQ_n & MREQ_n)),
	.OUT0(1'b0),
	.R800_mode(1'b0),
	.REG(cpu_reg),
	.DIRSet(1'b0),
	.DIR(212'd0)
);

// ------------------------------------------------------------------ CRTC
wire crtc_hs, crtc_vs, crtc_de;
wire [13:0] MA;
wire  [4:0] RA;
wire  [6:0] crtc_vc;
wire  [4:0] crtc_rc;
wire        crtc_adj, crtc_fs, crtc_le;
wire        split;
wire [13:0] split_addr;
wire  [2:0] vscroll;
wire        cclk_en_n, cclk_en_p;

UM6845R CRTC
(
	.CLOCK(clk),
	.CLKEN(cclk_en_n),
	.nCLKEN(cclk_en_p),
	.nRESET(~reset),
	.CRTC_TYPE(1'b1),            // (the Plus's is type 3; MiSTer's type 1 is the nearest)
	.VSCROLL(vscroll),
	.ENABLE(io_rd | io_wr),
	.nCS(A[14]),
	.R_nW(A[9]),
	.RS(A[8]),
	.DI(~RD_n ? 8'hFF : D),
	.DO(crtc_dout),
	.SNA_LOAD(1'b0),
	.SNA_ADDR(5'd0),
	.SNA_REGS(144'd0),
	.VSYNC(crtc_vs),
	.HSYNC(crtc_hs),
	.DE(crtc_de),
	.FIELD(),
	.CURSOR(),
	.MA(MA),
	.RA(RA),
	.SPLIT(split),
	.SPLIT_ADDR(split_addr),
	.LPSTB(lpen),
	.VC(crtc_vc),
	.RC(crtc_rc),
	.IN_ADJ(crtc_adj),
	.LAST_LINE(),
	.FRAME_START(crtc_fs),
	.LINE_END(crtc_le)
);

// the video address, with the ASIC's vertical soft scroll on the scan line
wire  [2:0] ra_s = RA[2:0] + vscroll;
wire [14:0] crtc_vram_addr = {MA[13:12], ra_s, MA[9:0]};

// ------------------------------------------------------------------ RAM: 64 KB, two 32 KB halves (even, odd bytes)
// Port A: the CPU, a byte.  Port B: the video (a word for the gate
// array's two fetches) and the ASIC's DMA.
reg   [7:0] ram_e [0:32767];
reg   [7:0] ram_o [0:32767];
reg         a0_d = 0;
reg   [7:0] qe = 0, qo = 0;
wire        ram_we = mem_wr & ~map_asic & ~reset;
always @(posedge clk) begin
	if (ram_we & ~A[0]) ram_e[A[15:1]] <= D;
	qe <= ram_e[A[15:1]];
end
always @(posedge clk) begin
	if (ram_we &  A[0]) ram_o[A[15:1]] <= D;
	qo <= ram_o[A[15:1]];
end
always @(posedge clk) a0_d <= A[0];
always @* ram_q = a0_d ? qo : qe;

wire        dma_rd;
wire [14:0] dma_addr;
reg  [14:0] vram_addr = 0;
reg  [15:0] pb_q = 0;
reg   [1:0] dma_cyc = 0;
reg  [15:0] vram_din = 0;
wire [14:0] pb_a = dma_rd ? dma_addr : vram_addr;
reg   [7:0] pbe = 0, pbo = 0;
always @(posedge clk) begin
	pbe <= ram_e[pb_a];
	pbo <= ram_o[pb_a];
	dma_cyc <= {dma_cyc[0], dma_rd};
	if (!dma_cyc[0]) vram_din <= {pbo, pbe};    // (a DMA read's word is not the video's)
end
wire [15:0] dma_q = {pbo, pbe};                 // (two clocks after dma_rd: gx_asic takes it then)

// the gate array's two video fetches a microsecond (MiSTer's)
wire crtc_shift;
wire e244_n, cpu_n, ras_n, cas_n;
reg  vram_bs = 0;
reg  [7:0] vram_d = 0;
reg  [7:0] vram_din_shift = 0;
always @(posedge clk) begin
	reg cas_n_old;
	cas_n_old <= cas_n;
	if (!cpu_n) vram_bs <= 0;
	else begin
		vram_addr <= crtc_vram_addr;
		if (!ras_n & !cas_n_old & cas_n) vram_bs <= 1;
		if (!ras_n & !cas_n)
			if (crtc_shift) begin
				if (vram_bs) vram_din_shift <= crtc_de ? vram_din[15:8] : 8'd0;
				vram_d <= vram_bs ? vram_din[7:0] : vram_din_shift;
			end else
				vram_d <= vram_bs ? vram_din[15:8] : vram_din[7:0];
	end
end

// ------------------------------------------------------------------ sync filter (MiSTer's crt_filter: clean syncs)
wire hsync_f, vsync_f;
crt_filter crt_filter
(
	.CLK(clk),
	.CE_4(phi_en_n),
	.HSYNC_I(crtc_hs),
	.VSYNC_I(crtc_vs),
	.HSYNC_O(hsync_f),
	.VSYNC_O(vsync_f),
	.HBLANK(),
	.VBLANK(),
	.SHIFT(crtc_shift)
);
assign hsync = hsync_f;
assign vsync = vsync_f;

// ------------------------------------------------------------------ gate array
wire [7:0] ga_din = e244_n ? vram_d : D;
wire       ga_int_n;
wire [1:0] romcfg;
wire       inkw;
wire [4:0] inkw_idx, inkw_col, pen;
wire       pen_ink, pen_blank;
wire       unl;

ga40010 GateArray (
	.clk(clk),
	.cen_16(ce_16),
	.fast(1'b0),
	.RESET_N(~reset),
	.A(A[15:14]),
	.D(ga_din),
	.MREQ_N(MREQ_n),
	.M1_N(M1_n),
	.RD_N(RD_n),
	.IORQ_N(IORQ_n),
	.HSYNC_I(crtc_hs),
	.VSYNC_I(crtc_vs),
	.DISPEN(crtc_de),
	.CCLK(),
	.CCLK_EN_P(cclk_en_p),
	.CCLK_EN_N(cclk_en_n),
	.PHI_N(),
	.PHI_EN_N(phi_en_n),
	.PHI_EN_P(phi_en_p),
	.RAS_N(ras_n),
	.CAS_N(cas_n),
	.READY(ready),
	.CASAD_N(),
	.CPU_N(cpu_n),
	.MWE_N(),
	.E244_N(e244_n),
	.ROMEN_N(),
	.RAMRD_N(),
	.ROM(),
	.HSYNC_O(),
	.VSYNC_O(),
	.VBLANK(),
	.MODE(),
	.SYNC_N(),
	.INT_N(ga_int_n),
	.BLUE_OE_N(), .BLUE(), .GREEN_OE_N(), .GREEN(), .RED_OE_N(), .RED(),
	.SNA_LOAD(1'b0),
	.SNA_INKSEL(5'd0),
	.SNA_PALETTE(136'd0),
	.SNA_CONFIG(8'd0),
	.PLUS_UNLOCKED(unl),
	.ROMCFG(romcfg),
	.INKW(inkw),
	.INKW_IDX(inkw_idx),
	.INKW_COL(inkw_col),
	.PEN(pen),
	.PEN_INK(pen_ink),
	.PEN_BLANK(pen_blank)
);

// ------------------------------------------------------------------ the Plus ASIC
wire       psg_we;
wire [3:0] psg_reg;
wire [7:0] psg_data;

gx_asic ASIC
(
	.clk(clk),
	.reset(reset),
	.ce_16(ce_16),
	.A(A),
	.D(D),
	.mem_rd(mem_rd),
	.mem_wr(mem_wr),
	.io_wr(io_wr),
	.m1(~M1_n),
	.iorq(~IORQ_n & MREQ_n),
	.dout(asic_dout),
	.dout_en(asic_dout_en),
	.romcfg(romcfg),
	.map_asic(map_asic),
	.map_rom(map_rom),
	.rom_page(rom_page),
	.unlocked(unl),
	.hsync(crtc_hs),
	.vc(crtc_vc),
	.rc(crtc_rc),
	.in_adj(crtc_adj),
	.frame_start(crtc_fs),
	.line_end(crtc_le),
	.split(split),
	.split_addr(split_addr),
	.vscroll(vscroll),
	.ga_int_n(ga_int_n),
	.int_n(int_n),
	.inkw(inkw),
	.inkw_idx(inkw_idx),
	.inkw_col(inkw_col),
	.pen(pen),
	.pen_ink(pen_ink),
	.pen_blank(pen_blank),
	.rgb(rgb),
	.pix_blank(pix_blank),
	.pix_ink(pix_ink),
	.dma_rd(dma_rd),
	.dma_addr(dma_addr),
	.dma_q(dma_q),
	.psg_we(psg_we),
	.psg_reg(psg_reg),
	.psg_data(psg_data),
	.adc(adc),
	.im2(cpu_im2)
);
assign unlocked = unl;
assign rom_a    = {rom_page, A[13:0]};
assign rom_sel  = map_rom;

// ------------------------------------------------------------------ PPI and PSG
wire [7:0] portC, portAout, portAin;
wire [7:0] kbd_out;

i8255 PPI
(
	.reset(reset),
	.clk_sys(clk),
	.addr(A[9:8]),
	.idata(D),
	.odata(ppi_dout),
	.cs(~A[11]),
	.we(io_wr),
	.oe(io_rd),
	.ipa(portAin),
	.opa(portAout),
	.ipb({1'b1, 2'b11, 4'b1111, crtc_vs}),    // (no tape; the PPI's "jumpers" all up: Amstrad, 50 Hz)
	.opb(),
	.ipc(8'hFF),
	.opc(portC),
	.sna_load(1'b0),
	.sna_opa(8'd0),
	.sna_opb(8'd0),
	.sna_opc(8'd0),
	.sna_control(8'd0)
);

YM2149 PSG
(
	.RESET(reset),
	.CLK(clk),
	.CE(cclk_en_p),
	.SEL(1'b0),
	.MODE(1'b0),
	.BC(portC[6]),
	.BDIR(portC[7]),
	.DI(portAout),
	.DO(portAin),
	.CHANNEL_A(ch_a),
	.CHANNEL_B(ch_b),
	.CHANNEL_C(ch_c),
	.ACTIVE(),
	.IOA_in(kbd_out),
	.IOA_out(),
	.IOB_in(8'hFF),
	.IOB_out(),
	.DMA_WE(psg_we),
	.DMA_REG(psg_reg),
	.DMA_DI(psg_data),
	.SNA_LOAD(1'b0),
	.SNA_ADDR(4'd0),
	.SNA_REGS(128'd0)
);

// the pads, read as the CPC's keyboard rows 9 (joystick 0) and 6
// (joystick 1): bit 0 up, 1 down, 2 left, 3 right, 4 fire 2, 5 fire 1;
// a pressed one is 0
wire [3:0] row = portC[3:0];
// (0.6) and the keyboard's keys on every row (row 9 bit 7: Del)
wire [7:0] krow = row <= 4'd9 ? keys[{row[3:0], 3'd0} +: 8] : 8'h00;
assign kbd_out = ~krow & (row == 4'd9 ? ~{2'b00, joy1[4], joy1[5], joy1[3], joy1[2], joy1[1], joy1[0]} :
                          row == 4'd6 ? ~{2'b00, joy2[4], joy2[5], joy2[3], joy2[2], joy2[1], joy2[0]} : 8'hFF);

endmodule
