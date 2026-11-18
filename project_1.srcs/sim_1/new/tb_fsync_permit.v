`timescale 1ns / 1ps

// Permit to start one DDR-to-MIPI frame from a single rising edge.
// An edge with no complete frame is dropped. An edge during a send is
// remembered once and used when that send ends, if the next frame is ready.
module tb_fsync_permit;
	reg clk = 0;
	reg running = 0;
	reg frame_ok = 0;
	reg at_boundary = 1;
	reg fsync_rise = 0;
	wire start;
	wire pending;

	always #5 clk = ~clk;

	fsync_permit dut (
		.clk(clk),
		.running(running),
		.frame_ok(frame_ok),
		.at_boundary(at_boundary),
		.fsync_rise(fsync_rise),
		.pending(pending),
		.start(start)
	);

	task fail;
		input [255:0] msg;
		begin
			$display("FAIL %0s start=%b pending=%b run=%b ok=%b edge=%b",
				msg, start, pending, running, frame_ok, at_boundary);
			$finish;
		end
	endtask

	task settle;
		begin
			@(negedge clk);
			#1;
		end
	endtask

	initial begin
		@(negedge clk);
		running = 0;
		frame_ok = 0;
		at_boundary = 1;
		fsync_rise = 1;
		#1;
		if (start !== 1'b0 || pending !== 1'b0)
			fail("idle edge without a frame must be ignored");
		@(posedge clk);
		settle();
		fsync_rise = 0;
		#1;
		if (start !== 1'b0 || pending !== 1'b0)
			fail("ignored edge must not stay pending");

		frame_ok = 1;
		fsync_rise = 1;
		#1;
		if (start !== 1'b1)
			fail("edge with a ready frame must start");
		@(posedge clk);
		settle();
		fsync_rise = 0;
		#1;
		if (pending !== 1'b0 || start !== 1'b0)
			fail("a used edge must not start a second frame");

		running = 1;
		at_boundary = 0;
		frame_ok = 1;
		fsync_rise = 1;
		#1;
		if (start !== 1'b0)
			fail("edge during a send must not start immediately");
		@(posedge clk);
		settle();
		fsync_rise = 0;
		#1;
		if (pending !== 1'b1)
			fail("edge during a send must be remembered");
		fsync_rise = 1;
		@(posedge clk);
		settle();
		fsync_rise = 0;
		#1;
		if (pending !== 1'b1)
			fail("a second edge during the same send must not queue");

		at_boundary = 1;
		frame_ok = 0;
		#1;
		if (start !== 1'b0)
			fail("remembered edge must not start without a complete frame");
		@(posedge clk);
		settle();
		if (pending !== 1'b0)
			fail("remembered edge is dropped when the next frame is not ready");

		running = 1;
		at_boundary = 0;
		frame_ok = 1;
		fsync_rise = 1;
		@(posedge clk);
		settle();
		fsync_rise = 0;
		at_boundary = 1;
		frame_ok = 1;
		#1;
		if (start !== 1'b1)
			fail("remembered edge must start once the send ends");
		@(posedge clk);
		settle();
		if (pending !== 1'b0 || start !== 1'b0)
			fail("stopped edges must leave the lane idle");

		$display("PASS tb_fsync_permit");
		$finish;
	end
endmodule
