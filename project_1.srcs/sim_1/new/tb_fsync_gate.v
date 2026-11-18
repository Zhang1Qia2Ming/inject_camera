`timescale 1ns / 1ps

// A gated lane waits at the frame boundary until fsync_rise.
module tb_fsync_gate;
	reg clk = 0;
	reg frame_ok = 1;
	reg fsync_rise = 0;
	wire frame_start;
	wire frame_done;
	integer starts = 0;
	integer dones = 0;
	integer guard;

	always #5 clk = ~clk;

	mipi_gen_uyvy_lane #(
		.H_TOTAL(4), .H_ACTIVE(1),
		.V_TOTAL(2), .V_ACTIVE(1),
		.BYTE_NUM(8), .USE_RESERVED_ROM(0),
		.FSYNC_GATE(1)
	) dut (
		.clk(clk),
		.tlast(), .tuser(), .tvalid(), .tdata(),
		.tready(1'b1),
		.frame_ok(frame_ok),
		.frame_start(frame_start),
		.frame_done(frame_done),
		.pix_data(64'h1080108010801080),
		.pix_valid(1'b1),
		.pix_ready(),
		.fsync_rise(fsync_rise),
		.state_dbg()
	);

	always @(posedge clk) begin
		if (frame_start)
			starts <= starts + 1;
		if (frame_done)
			dones <= dones + 1;
	end

	task fail;
		input [255:0] msg;
		begin
			$display("FAIL %0s starts=%0d dones=%0d", msg, starts, dones);
			$finish;
		end
	endtask

	initial begin
		for (guard = 0; guard < 20; guard = guard + 1)
			@(posedge clk);
		if (starts !== 0)
			fail("lane started without an edge");

		@(negedge clk);
		fsync_rise = 1;
		@(negedge clk);
		fsync_rise = 0;
		for (guard = 0; guard < 30; guard = guard + 1)
			@(posedge clk);
		if (starts !== 1 || dones !== 1)
			fail("one edge must produce one frame");

		@(negedge clk);
		fsync_rise = 1;
		@(negedge clk);
		fsync_rise = 0;
		// The pulse lands while the previous frame has already ended,
		// so it starts the next one. A further quiet period must not
		// start a third frame.
		for (guard = 0; guard < 30; guard = guard + 1)
			@(posedge clk);
		if (starts !== 2)
			fail("a second edge must produce a second frame only");

		$display("PASS tb_fsync_gate");
		$finish;
	end
endmodule
