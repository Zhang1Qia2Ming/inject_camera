`timescale 1ns / 1ps

// Default raster of mipi_gen_uyvy, with tready and pixels always ready.
// One frame must finish in H_TOTAL*V_TOTAL clocks, and that interval at
// 150 MHz must be strictly under one 30 Hz slot. Active size stays
// 960 beats by 2166 lines.
module tb_mipi_frame_period;
	localparam integer H_TOTAL = 2268;
	localparam integer V_TOTAL = 2200;
	localparam integer H_ACTIVE = 960;
	localparam integer V_ACTIVE = 2166;
	localparam integer EXPECTED = H_TOTAL * V_TOTAL;
	localparam integer CLK_HZ = 150000000;

	reg clk = 0;
	reg frame_ok = 0;
	wire tx1_start;
	wire tx1_done;
	wire tx2_done;
	wire tx4_done;
	wire tvalid;
	wire tlast;
	wire [95:0] tuser;
	integer cycles = 0;
	integer lines = 0;
	integer beats = 0;
	integer line_beats = 0;
	reg armed = 0;
	reg saw_line = 0;

	always #5 clk = ~clk;

	mipi_gen_uyvy #(.FSYNC_GATE(0)) dut (
		.clk(clk),
		.dbg_clk(clk),
		.fsync_in(1'b0),
		.fsync_en(1'b1),
		.fsync_mon_rise(),
		.video_out_tlast(tlast),
		.video_out_tuser(tuser),
		.video_out_tvalid(tvalid),
		.video_out_tdata(),
		.video_out_tready(1'b1),
		.tx1_frame_ok(frame_ok),
		.tx1_frame_start(tx1_start),
		.tx1_frame_done(tx1_done),
		.tx1_pix_data(64'h1080108010801080),
		.tx1_pix_valid(1'b1),
		.tx1_pix_ready(),
		.video2_tlast(),
		.video2_tuser(),
		.video2_tvalid(),
		.video2_tdata(),
		.video2_tready(1'b1),
		.tx2_frame_ok(frame_ok),
		.tx2_frame_start(),
		.tx2_frame_done(tx2_done),
		.tx2_pix_data(64'h1080108010801080),
		.tx2_pix_valid(1'b1),
		.tx2_pix_ready(),
		.video4_tlast(),
		.video4_tuser(),
		.video4_tvalid(),
		.video4_tdata(),
		.video4_tready(1'b1),
		.tx4_frame_ok(frame_ok),
		.tx4_frame_start(),
		.tx4_frame_done(tx4_done),
		.tx4_pix_data(64'h1080108010801080),
		.tx4_pix_valid(1'b1),
		.tx4_pix_ready(),
		.dbg_bus()
	);

	always @(posedge clk) begin
		if (tvalid) begin
			beats <= beats + 1;
			line_beats <= line_beats + 1;
			if (!saw_line) begin
				saw_line <= 1;
				if (tuser[69:64] !== 6'h1e || tuser[63:48] !== 16'd7680) begin
					$display("FAIL contract dt=%h wc=%0d",
						tuser[69:64], tuser[63:48]);
					$fatal;
				end
			end
			if (tlast) begin
				if (line_beats + 1 != H_ACTIVE) begin
					$display("FAIL line beats %0d", line_beats + 1);
					$fatal;
				end
				line_beats <= 0;
				lines <= lines + 1;
			end
		end
	end

	initial begin
		if (EXPECTED * 30 >= CLK_HZ) begin
			$display("FAIL raster %0d clocks is not under 30 Hz at %0d",
				EXPECTED, CLK_HZ);
			$fatal;
		end
		repeat (4) @(posedge clk);
		frame_ok <= 1;
		wait (tx1_start === 1'b1);
		@(posedge clk);
		armed = 1;
		while (tx1_done !== 1'b1) begin
			@(posedge clk);
			cycles = cycles + 1;
			if (cycles > EXPECTED) begin
				$display("FAIL frame exceeded %0d clocks", EXPECTED);
				$fatal;
			end
		end
		if (cycles !== EXPECTED || tx2_done !== 1'b1 || tx4_done !== 1'b1) begin
			$display("FAIL clocks=%0d expected=%0d tx2=%b tx4=%b",
				cycles, EXPECTED, tx2_done, tx4_done);
			$fatal;
		end
		if (lines !== V_ACTIVE || beats !== V_ACTIVE * H_ACTIVE) begin
			$display("FAIL lines=%0d beats=%0d", lines, beats);
			$fatal;
		end
		$display("PASS tb_mipi_frame_period");
		$finish;
	end
endmodule
