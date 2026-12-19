// NEXTGX4000 clock generation for the ZX Spectrum Next (Artix-7)
//
// NEXT7800's scheme (clocks_a78.v, from NEXTMegaCD): integer HDMI clocks off
// the oscillator, and the console's clock made from the pixel clock so that
// its lines and the output's lines keep step, with no frame buffer.
//
//   pllv: 50 MHz x 27 = 1350 MHz VCO
//     clk_pix  = 27.000 MHz   720x480p pixel clock (CEA exact)
//     clk_pix5 = 135.00 MHz   480p HDMI serialiser
//     clk_ph   = clk_pix, +27 deg (2.8 ns): VGA DAC data
//   mmcm_s: 27 MHz / 2 x 50.125 = 676.6875 MHz VCO, / 10.5 = 64.4464 MHz:
//     clk_sys.  A CPC line (1024 hi-res pixels of four clocks: 4096) is then
//     63.556 us, two 858-clock 480p lines or three 1573-clock 720p lines
//     to 17 parts in a million (the frame lock takes up the rest: a few
//     clocks a frame).  (A real CPC's line is 64 us: 0.7 % fast.)
//   pll:  27 MHz x 55 = 1485 MHz VCO
//     clk_hd   = 74.250 MHz   1280x720p pixel clock (CEA exact)
//     clk_hd5  = 371.25 MHz   720p HDMI serialiser
//
// clk_vid / clk_vid5 are the output's pixel and serialiser clocks: the 480p
// pair, or the 720p pair when sel720 (BUFGMUX_CTRL, glitch free).
//
// GPL-3.0

module clocks_gx
(
	input  clk_50,
	input  sel720,
	output clk_sys,
	output clk_pix,
	output clk_ph,
	output clk_vid,
	output clk_vid5,
	output locked,         // the video clocks
	output locked_sys      // clk_sys
);

wire clk_50b;
BUFG b50 (.I(clk_50), .O(clk_50b));

// ---- 480p clocks: integer PLL off the oscillator
wire vfb, vfb_buf, v0, v1, v2, locked_v;
PLLE2_BASE #(
	.BANDWIDTH      ("OPTIMIZED"),
	.CLKIN1_PERIOD  (20.0),
	.DIVCLK_DIVIDE  (1),
	.CLKFBOUT_MULT  (27),        // VCO 1350 MHz
	.CLKOUT0_DIVIDE (50),        // 27.000 MHz
	.CLKOUT1_DIVIDE (10),        // 135.00 MHz
	.CLKOUT2_DIVIDE (50),        // 27.000 MHz, delayed
	.CLKOUT2_PHASE  (27.0),
	.STARTUP_WAIT   ("FALSE")
) pllv (
	.CLKIN1  (clk_50b),
	.CLKFBIN (vfb_buf),
	.CLKFBOUT(vfb),
	.CLKOUT0 (v0),
	.CLKOUT1 (v1),
	.CLKOUT2 (v2),
	.CLKOUT3 (), .CLKOUT4 (), .CLKOUT5 (),
	.LOCKED  (locked_v),
	.PWRDWN  (1'b0),
	.RST     (1'b0)
);
BUFG bvfb (.I(vfb), .O(vfb_buf));
BUFG b1   (.I(v0), .O(clk_pix));
BUFG b3   (.I(v2), .O(clk_ph));

// ---- the console clock, from clk_pix
wire fbs, fbs_buf, s0, locked_s;
MMCME2_BASE #(
	.BANDWIDTH        ("OPTIMIZED"),
	.CLKIN1_PERIOD    (37.037),
	.DIVCLK_DIVIDE    (2),
	.CLKFBOUT_MULT_F  (50.125),  // VCO 676.6875 MHz
	.CLKOUT0_DIVIDE_F (10.5),    // 64.4464 MHz
	.STARTUP_WAIT     ("FALSE")
) mmcm_s (
	.CLKIN1   (clk_pix),
	.CLKFBIN  (fbs_buf),
	.CLKFBOUT (fbs),
	.CLKFBOUTB(),
	.CLKOUT0  (s0),
	.CLKOUT0B (),
	.CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (),
	.CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (),
	.LOCKED   (locked_s),
	.PWRDWN   (1'b0),
	.RST      (~locked_v)
);
BUFG bfbs (.I(fbs), .O(fbs_buf));
BUFGCE bsys (.I(s0), .CE(locked_s), .O(clk_sys));

// ---- 720p: 74.25 MHz and five times it, in phase, from clk_pix
wire pfb, pfb_buf, p0, p1, locked_p;
PLLE2_BASE #(
	.BANDWIDTH      ("OPTIMIZED"),
	.CLKIN1_PERIOD  (37.037),
	.DIVCLK_DIVIDE  (1),
	.CLKFBOUT_MULT  (55),        // VCO 1485 MHz
	.CLKOUT0_DIVIDE (20),        // 74.250 MHz
	.CLKOUT1_DIVIDE (4),         // 371.25 MHz
	.STARTUP_WAIT   ("FALSE")
) pll (
	.CLKIN1  (clk_pix),
	.CLKFBIN (pfb_buf),
	.CLKFBOUT(pfb),
	.CLKOUT0 (p0),
	.CLKOUT1 (p1),
	.CLKOUT2 (), .CLKOUT3 (), .CLKOUT4 (), .CLKOUT5 (),
	.LOCKED  (locked_p),
	.PWRDWN  (1'b0),
	.RST     (~locked_v)
);
BUFG bpfb (.I(pfb), .O(pfb_buf));

// the output clocks: 480p or 720p
BUFGMUX_CTRL mvid  (.I0(v0), .I1(p0), .S(sel720), .O(clk_vid));
BUFGMUX_CTRL mvid5 (.I0(v1), .I1(p1), .S(sel720), .O(clk_vid5));

assign locked_sys = locked_s;
assign locked = locked_v & locked_p;

endmodule
