`timescale 1ns / 1ps

// Deliver one D10 rising edge to XDMA user IRQ 0.
// The request stays high until the DMA ack. Edges that arrive while it
// is held are not queued. IRQ bits 3:1 stay low.
module fsync_irq (
	input clk,
	input resetn,
	input fsync_in,
	input [3:0] usr_irq_ack,
	output [3:0] usr_irq_req
);
	reg meta = 1'b0;
	reg sync = 1'b0;
	reg sync_d = 1'b0;
	reg req = 1'b0;

	always @(posedge clk) begin
		if (!resetn) begin
			meta <= 1'b0;
			sync <= 1'b0;
			sync_d <= 1'b0;
			req <= 1'b0;
		end else begin
			meta <= fsync_in;
			sync <= meta;
			sync_d <= sync;
			if (req) begin
				if (usr_irq_ack[0])
					req <= 1'b0;
			end else if (sync && !sync_d) begin
				req <= 1'b1;
			end
		end
	end

	assign usr_irq_req = {3'b0, req};
endmodule
