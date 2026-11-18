`timescale 1ns / 1ps

// One shared rising-edge pulse permits at most one frame start.
// running: a frame is already moving toward MIPI.
// at_boundary: the lane is idle, or this is the last beat of the current frame.
// frame_ok: the next DDR slot is complete.
module fsync_permit (
	input clk,
	input running,
	input frame_ok,
	input at_boundary,
	input fsync_rise,
	output reg pending = 1'b0,
	output start
);
	wire rise_keeps = fsync_rise && (running || frame_ok);
	wire seen = pending || rise_keeps;

	assign start = at_boundary && frame_ok && seen;

	always @(posedge clk) begin
		if ((at_boundary && frame_ok && seen) ||
		    (at_boundary && !frame_ok && seen))
			pending <= 1'b0;
		else if (rise_keeps)
			pending <= 1'b1;
	end
endmodule
