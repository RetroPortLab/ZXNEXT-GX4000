// The T80 (VHDL) as a black box, for tools/elab_check.py only (slang reads
// no VHDL; Vivado reads rtl/T80/*.vhd)
module T80pa (
	input reset_n, input clk, input cen_p, input cen_n, input wait_n, input int_n, input nmi_n, input busrq_n,
	output m1_n, output mreq_n, output iorq_n, output rd_n, output wr_n, output rfsh_n, output halt_n, output busak_n,
	output [15:0] a, input [7:0] di, output [7:0] \do , output [211:0] REG, input DIRSet, input [211:0] DIR
);
endmodule
