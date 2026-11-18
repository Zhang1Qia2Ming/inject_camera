`timescale 1ns / 1ps

// Pin edges are counted before the switch. The switch blocks the permit
// pulse, and opening it while D10 is already high does not invent an edge.
module tb_fsync_ctrl;
	reg aclk = 0;
	reg aresetn = 0;
	reg [11:0] awaddr = 0;
	reg awvalid = 0;
	wire awready;
	reg [31:0] wdata = 0;
	reg [3:0] wstrb = 4'hf;
	reg wvalid = 0;
	wire wready;
	wire [1:0] bresp;
	wire bvalid;
	reg bready = 0;
	reg [11:0] araddr = 0;
	reg arvalid = 0;
	wire arready;
	wire [31:0] rdata;
	wire [1:0] rresp;
	wire rvalid;
	reg rready = 0;

	reg fclk = 0;
	reg fsync_in = 0;
	wire mon_rise;
	wire fsync_pulse;
	wire fsync_en;

	integer pulses = 0;
	integer rises = 0;
	integer guard;
	reg [31:0] got;

	always #5 aclk = ~aclk;
	always #3.333 fclk = ~fclk;

	fsync_gate dut_gate (
		.clk(fclk),
		.fsync_in(fsync_in),
		.fsync_en(fsync_en),
		.mon_rise(mon_rise),
		.fsync_pulse(fsync_pulse),
		.fsync_level()
	);

	fsync_ctrl dut_ctrl (
		.s_axi_aclk(aclk),
		.s_axi_aresetn(aresetn),
		.s_axi_awaddr(awaddr),
		.s_axi_awvalid(awvalid),
		.s_axi_awready(awready),
		.s_axi_wdata(wdata),
		.s_axi_wstrb(wstrb),
		.s_axi_wvalid(wvalid),
		.s_axi_wready(wready),
		.s_axi_bresp(bresp),
		.s_axi_bvalid(bvalid),
		.s_axi_bready(bready),
		.s_axi_araddr(araddr),
		.s_axi_arvalid(arvalid),
		.s_axi_arready(arready),
		.s_axi_rdata(rdata),
		.s_axi_rresp(rresp),
		.s_axi_rvalid(rvalid),
		.s_axi_rready(rready),
		.fclk(fclk),
		.mon_rise(mon_rise),
		.fsync_en(fsync_en)
	);

	always @(posedge fclk) begin
		if (fsync_pulse)
			pulses <= pulses + 1;
		if (mon_rise)
			rises <= rises + 1;
	end

	task fail;
		input [255:0] msg;
		begin
			$display("FAIL %0s pulses=%0d rises=%0d en=%b",
				msg, pulses, rises, fsync_en);
			$finish;
		end
	endtask

	task axi_write;
		input [11:0] addr;
		input [31:0] data;
		integer n;
		begin
			@(posedge aclk);
			awaddr <= addr;
			awvalid <= 1'b1;
			wdata <= data;
			wstrb <= 4'hf;
			wvalid <= 1'b1;
			bready <= 1'b1;
			n = 0;
			while (!(awready && wready)) begin
				@(posedge aclk);
				n = n + 1;
				if (n > 40)
					fail("write address stalled");
			end
			@(posedge aclk);
			awvalid <= 1'b0;
			wvalid <= 1'b0;
			n = 0;
			while (!bvalid) begin
				@(posedge aclk);
				n = n + 1;
				if (n > 40)
					fail("write response stalled");
			end
			@(posedge aclk);
			bready <= 1'b0;
		end
	endtask

	task axi_read;
		input [11:0] addr;
		output [31:0] data;
		integer n;
		begin
			@(posedge aclk);
			araddr <= addr;
			arvalid <= 1'b1;
			rready <= 1'b1;
			n = 0;
			while (!arready) begin
				@(posedge aclk);
				n = n + 1;
				if (n > 40)
					fail("read address stalled");
			end
			@(posedge aclk);
			arvalid <= 1'b0;
			n = 0;
			while (!rvalid) begin
				@(posedge aclk);
				n = n + 1;
				if (n > 80)
					fail("read data stalled");
			end
			data = rdata;
			@(posedge aclk);
			rready <= 1'b0;
		end
	endtask

	task fsync_edges;
		input integer count;
		integer i;
		begin
			for (i = 0; i < count; i = i + 1) begin
				fsync_in = 1'b1;
				repeat (8) @(posedge fclk);
				fsync_in = 1'b0;
				repeat (8) @(posedge fclk);
			end
			repeat (6) @(posedge fclk);
		end
	endtask

	initial begin
		repeat (4) @(posedge aclk);
		aresetn = 1'b1;
		repeat (8) @(posedge fclk);
		if (fsync_en !== 1'b1)
			fail("reset must leave fsync enabled");

		axi_read(12'h00, got);
		if (got !== 32'd1)
			fail("control register reset value");

		pulses = 0;
		rises = 0;
		fsync_edges(4);
		if (pulses !== 4 || rises !== 4)
			fail("open switch must pass every rising edge");

		axi_read(12'h04, got);
		if (got !== 32'd4)
			fail("counter must return edges since the last read");
		axi_read(12'h04, got);
		if (got !== 32'd0)
			fail("a second read must see a cleared counter");

		axi_write(12'h00, 32'd0);
		repeat (12) @(posedge fclk);
		if (fsync_en !== 1'b0)
			fail("fsync_stop must close the switch");
		pulses = 0;
		rises = 0;
		fsync_edges(3);
		if (pulses !== 0 || rises !== 3)
			fail("closed switch must stop permit pulses and still count");
		axi_read(12'h04, got);
		if (got !== 32'd3)
			fail("counter watches the pin before the switch");

		fsync_in = 1'b1;
		repeat (8) @(posedge fclk);
		pulses = 0;
		axi_write(12'h00, 32'd1);
		repeat (16) @(posedge fclk);
		if (fsync_en !== 1'b1)
			fail("fsync_start must open the switch");
		if (pulses !== 0)
			fail("opening the switch on a high pin must not create an edge");

		fsync_in = 1'b0;
		repeat (8) @(posedge fclk);
		pulses = 0;
		rises = 0;
		fsync_edges(1);
		if (pulses !== 1 || rises !== 1)
			fail("the next real rising edge must pass");

		for (guard = 0; guard < 300; guard = guard + 1) begin
			fsync_in = 1'b1;
			repeat (4) @(posedge fclk);
			fsync_in = 1'b0;
			repeat (4) @(posedge fclk);
		end
		repeat (6) @(posedge fclk);
		axi_read(12'h04, got);
		if (got !== 32'd255)
			fail("counter must saturate at 255");

		$display("PASS tb_fsync_ctrl");
		$finish;
	end
endmodule
