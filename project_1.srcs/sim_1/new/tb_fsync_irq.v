`timescale 1ns / 1ps

// One D10 rising edge raises user IRQ 0 and holds it until ack.
// A second edge while the request is held does not queue another IRQ.
module tb_fsync_irq;
	reg clk = 0;
	reg resetn = 0;
	reg fsync_in = 0;
	reg [3:0] usr_irq_ack = 4'b0;
	wire [3:0] usr_irq_req;

	always #2 clk = ~clk;

	fsync_irq dut (
		.clk(clk),
		.resetn(resetn),
		.fsync_in(fsync_in),
		.usr_irq_ack(usr_irq_ack),
		.usr_irq_req(usr_irq_req)
	);

	task fail;
		input [255:0] msg;
		begin
			$display("FAIL %0s req=%b ack=%b fsync=%b",
				msg, usr_irq_req, usr_irq_ack, fsync_in);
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
		repeat (4) @(posedge clk);
		resetn = 1;
		settle();
		if (usr_irq_req !== 4'b0000)
			fail("reset must leave the request low");

		fsync_in = 1;
		repeat (6) settle();
		if (usr_irq_req !== 4'b0001)
			fail("a rising edge must raise irq 0");

		fsync_in = 0;
		repeat (3) settle();
		fsync_in = 1;
		repeat (4) settle();
		if (usr_irq_req !== 4'b0001)
			fail("an edge during a held request must not queue");

		@(negedge clk);
		usr_irq_ack = 4'b0001;
		@(negedge clk);
		#1;
		if (usr_irq_req !== 4'b0000)
			fail("ack must drop the held request");
		usr_irq_ack = 4'b0000;
		repeat (4) settle();
		if (usr_irq_req !== 4'b0000)
			fail("a held edge must not fire again after ack");

		fsync_in = 0;
		repeat (3) settle();
		fsync_in = 1;
		repeat (6) settle();
		if (usr_irq_req !== 4'b0001)
			fail("the next rising edge must raise irq 0 again");

		$display("PASS tb_fsync_irq");
		$finish;
	end
endmodule
