`timescale 1ns/1ps
// Synchronize one external frame-sync pin and measure its period.
// sample_clk is clk / (2*DIV_HALF). At 150 MHz and DIV_HALF 2048 that is
// 36.621 kHz, so a 4096-deep ILA covers a little over 100 ms.
module fsync_mon #(
	parameter integer DIV_HALF = 2048
) (
	input wire clk,
	input wire fsync_in,
	output wire fsync_sync,
	output reg [23:0] period_cycles = 24'd0,
	output reg sample_clk = 1'b0
);
	(* ASYNC_REG = "TRUE" *) reg meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg sync = 1'b0;
	reg sync_d = 1'b0;
	reg [23:0] count = 24'd0;
	reg [15:0] div = 16'd0;

	always @(posedge clk) begin
		meta <= fsync_in;
		sync <= meta;
		sync_d <= sync;
		if (sync && !sync_d) begin
			period_cycles <= count;
			count <= 24'd1;
		end else if (count != 24'hFFFFFF) begin
			count <= count + 24'd1;
		end
		if (div == DIV_HALF - 1) begin
			div <= 16'd0;
			sample_clk <= ~sample_clk;
		end else begin
			div <= div + 16'd1;
		end
	end

	assign fsync_sync = sync;
endmodule
