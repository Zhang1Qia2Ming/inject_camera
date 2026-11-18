// Rising edges 40 clocks apart must latch period_cycles == 40.
`timescale 1ns/1ps
module tb_fsync_mon;
	reg clk = 1'b0;
	reg fsync = 1'b0;
	wire sync;
	wire [23:0] period;
	wire sample_clk;
	integer edges;
	integer highs;

	fsync_mon #(.DIV_HALF(8)) dut (
		.clk(clk),
		.fsync_in(fsync),
		.fsync_sync(sync),
		.period_cycles(period),
		.sample_clk(sample_clk)
	);

	always #5 clk = ~clk;

	initial begin
		edges = 0;
		highs = 0;
		repeat (4) begin
			repeat (20) @(posedge clk);
			fsync <= 1'b1;
			repeat (20) @(posedge clk);
			fsync <= 1'b0;
		end
		repeat (6) @(posedge clk);
		if (period !== 24'd40) begin
			$display("FAIL period=%0d", period);
			$fatal(1);
		end
		repeat (200) begin
			@(posedge clk);
			if (sample_clk) highs = highs + 1;
		end
		if (highs == 0) begin
			$display("FAIL sample clock never rose");
			$fatal(1);
		end
		$display("PASS tb_fsync_mon");
		$finish;
	end
endmodule
