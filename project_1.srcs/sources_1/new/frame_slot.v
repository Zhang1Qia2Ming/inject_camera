`timescale 1ns / 1ps

// Three slots, each empty, writing, full, or reading.
// The write pointer takes only an empty slot, so it cannot lap onto the
// slot the read pointer still holds. The read pointer takes only a full
// slot and does not repeat when the next slot is empty.
// VDMA moves its write pointer on the s2mm pulse that wr_ready allows,
// and its read pointer on the fsync pulse that frame_ok allows.
module frame_slot (
	input        wr_clk,
	input        wr_rst,
	input        wr_start,
	input        wr_done,
	input        wr_abort,
	output       wr_ready,

	input        rd_clk,
	input        rd_rst,
	output       frame_ok,
	input        frame_start,
	input        frame_done,
	output reg   fsync
);
	localparam EMPTY   = 2'd0;
	localparam WRITING = 2'd1;
	localparam FULL    = 2'd2;
	localparam READING = 2'd3;

	wire rel_wr;
	wire pub_rd;

	pulse_sync u_rel (
		.src_clk(rd_clk), .src_rst(rd_rst), .src_pulse(frame_done),
		.dst_clk(wr_clk), .dst_rst(wr_rst), .dst_pulse(rel_wr)
	);
	pulse_sync u_pub (
		.src_clk(wr_clk), .src_rst(wr_rst), .src_pulse(wr_done),
		.dst_clk(rd_clk), .dst_rst(rd_rst), .dst_pulse(pub_rd)
	);

	function [1:0] slot_next;
		input [1:0] idx;
		begin
			slot_next = (idx == 2'd2) ? 2'd0 : (idx + 2'd1);
		end
	endfunction

	function [1:0] slot_get;
		input [5:0] cur;
		input [1:0] idx;
		begin
			case (idx)
				2'd0: slot_get = cur[1:0];
				2'd1: slot_get = cur[3:2];
				default: slot_get = cur[5:4];
			endcase
		end
	endfunction

	function [5:0] slot_put;
		input [5:0] cur;
		input [1:0] idx;
		input [1:0] val;
		reg [1:0] s0, s1, s2;
		begin
			s0 = cur[1:0];
			s1 = cur[3:2];
			s2 = cur[5:4];
			case (idx)
				2'd0: s0 = val;
				2'd1: s1 = val;
				default: s2 = val;
			endcase
			slot_put = {s2, s1, s0};
		end
	endfunction

	reg [5:0] wr_slots = 6'd0;
	reg [1:0] wr_ptr = 2'd0;
	reg [1:0] wr_open = 2'd0;
	reg       wr_busy = 1'b0;
	reg [1:0] wr_rd_ptr = 2'd0;
	reg [5:0] wr_slots_n;
	reg [1:0] wr_ptr_n, wr_open_n, wr_rd_ptr_n;
	reg       wr_busy_n;

	assign wr_ready = (slot_get(wr_slots, wr_ptr) == EMPTY);

	always @(*) begin
		wr_slots_n = wr_slots;
		wr_ptr_n = wr_ptr;
		wr_open_n = wr_open;
		wr_busy_n = wr_busy;
		wr_rd_ptr_n = wr_rd_ptr;

		if (rel_wr &&
		    ((slot_get(wr_slots_n, wr_rd_ptr_n) == FULL) ||
		     (slot_get(wr_slots_n, wr_rd_ptr_n) == READING))) begin
			wr_slots_n = slot_put(wr_slots_n, wr_rd_ptr_n, EMPTY);
			wr_rd_ptr_n = slot_next(wr_rd_ptr_n);
		end
		if (wr_abort && wr_busy_n) begin
			wr_slots_n = slot_put(wr_slots_n, wr_open_n, EMPTY);
			wr_ptr_n = wr_open_n;
			wr_busy_n = 1'b0;
		end else if (wr_start && (slot_get(wr_slots_n, wr_ptr_n) == EMPTY)) begin
			wr_open_n = wr_ptr_n;
			wr_slots_n = slot_put(wr_slots_n, wr_ptr_n, WRITING);
			wr_ptr_n = slot_next(wr_ptr_n);
			wr_busy_n = 1'b1;
		end
		if (wr_done && wr_busy_n &&
		    (slot_get(wr_slots_n, wr_open_n) == WRITING)) begin
			wr_slots_n = slot_put(wr_slots_n, wr_open_n, FULL);
			wr_busy_n = 1'b0;
		end else if (wr_done && !wr_busy_n &&
			     (slot_get(wr_slots_n, wr_ptr_n) == EMPTY)) begin
			wr_slots_n = slot_put(wr_slots_n, wr_ptr_n, FULL);
			wr_ptr_n = slot_next(wr_ptr_n);
		end
	end

	always @(posedge wr_clk) begin
		if (wr_rst) begin
			wr_slots <= 6'd0;
			wr_ptr <= 2'd0;
			wr_open <= 2'd0;
			wr_busy <= 1'b0;
			wr_rd_ptr <= 2'd0;
		end else begin
			wr_slots <= wr_slots_n;
			wr_ptr <= wr_ptr_n;
			wr_open <= wr_open_n;
			wr_busy <= wr_busy_n;
			wr_rd_ptr <= wr_rd_ptr_n;
		end
	end

	reg [5:0] rd_slots = 6'd0;
	reg [1:0] rd_ptr = 2'd0;
	reg       rd_busy = 1'b0;
	reg [1:0] rd_pub = 2'd0;
	reg [5:0] rd_slots_n;
	reg [1:0] rd_ptr_n, rd_pub_n;
	reg       rd_busy_n;
	wire [1:0] rd_look = rd_busy ? slot_next(rd_ptr) : rd_ptr;

	assign frame_ok = (slot_get(rd_slots, rd_look) == FULL);

	always @(*) begin
		rd_slots_n = rd_slots;
		rd_ptr_n = rd_ptr;
		rd_busy_n = rd_busy;
		rd_pub_n = rd_pub;

		if (pub_rd && (slot_get(rd_slots_n, rd_pub_n) == EMPTY)) begin
			rd_slots_n = slot_put(rd_slots_n, rd_pub_n, FULL);
			rd_pub_n = slot_next(rd_pub_n);
		end
		if (frame_done && rd_busy_n) begin
			rd_slots_n = slot_put(rd_slots_n, rd_ptr_n, EMPTY);
			rd_ptr_n = slot_next(rd_ptr_n);
			rd_busy_n = 1'b0;
		end
		if (frame_start && (slot_get(rd_slots_n, rd_ptr_n) == FULL)) begin
			rd_slots_n = slot_put(rd_slots_n, rd_ptr_n, READING);
			rd_busy_n = 1'b1;
		end
	end

	always @(posedge rd_clk) begin
		if (rd_rst) begin
			rd_slots <= 6'd0;
			rd_ptr <= 2'd0;
			rd_busy <= 1'b0;
			rd_pub <= 2'd0;
			fsync <= 1'b0;
		end else begin
			rd_slots <= rd_slots_n;
			rd_ptr <= rd_ptr_n;
			rd_busy <= rd_busy_n;
			rd_pub <= rd_pub_n;
			fsync <= frame_start;
		end
	end
endmodule
