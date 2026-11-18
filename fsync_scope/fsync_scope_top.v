`timescale 1ns/1ps
// Standalone D10 probe. Uses the board 200 MHz clock and does not include
// the UYVY, PCIe, or MIPI design.
module fsync_scope_top (
	input wire clk_200_p,
	input wire clk_200_n,
	input wire fsync_in
);
	wire clk_200;
	wire fsync_sync;
	wire sample_clk;
	wire [23:0] period_cycles;

	IBUFDS #(
		.DIFF_TERM("FALSE"),
		.IBUF_LOW_PWR("FALSE"),
		.IOSTANDARD("DIFF_SSTL12")
	) clk_ibuf (
		.I(clk_200_p),
		.IB(clk_200_n),
		.O(clk_200)
	);

	fsync_mon #(.DIV_HALF(2048)) mon (
		.clk(clk_200),
		.fsync_in(fsync_in),
		.fsync_sync(fsync_sync),
		.period_cycles(period_cycles),
		.sample_clk(sample_clk)
	);

	// ILA must use the free-running 200 MHz clock. The divided sample
	// clock is about 49 kHz, which is too slow for the debug hub.
	ila_fsync ila (
		.clk(clk_200),
		.probe0(fsync_sync),
		.probe1(period_cycles)
	);
endmodule
