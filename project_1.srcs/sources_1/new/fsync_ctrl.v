`timescale 1ns / 1ps

// AXI-Lite switch and edge counter for the D10 permit.
// 0x00 bit0: 1 passes D10 into the frame-start detector. Reset value is 1.
// 0x04: rising edges seen on the pin since the previous read. Reading clears it.
// The counter lives on fclk. A read holds RVALID until the snapshot is back.
module fsync_ctrl (
	(* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aclk, ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn" *)
	input s_axi_aclk,
	(* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aresetn, POLARITY ACTIVE_LOW" *)
	input s_axi_aresetn,

	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
	input [11:0] s_axi_awaddr,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
	input s_axi_awvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
	output reg s_axi_awready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
	input [31:0] s_axi_wdata,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
	input [3:0] s_axi_wstrb,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
	input s_axi_wvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
	output reg s_axi_wready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
	output reg [1:0] s_axi_bresp,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
	output reg s_axi_bvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
	input s_axi_bready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
	input [11:0] s_axi_araddr,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
	input s_axi_arvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
	output reg s_axi_arready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
	output reg [31:0] s_axi_rdata,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
	output reg [1:0] s_axi_rresp,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
	output reg s_axi_rvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, DATA_WIDTH 32, PROTOCOL AXI4LITE, ADDR_WIDTH 12" *)
	input s_axi_rready,

	input fclk,
	input mon_rise,
	output fsync_en
);
	localparam [1:0] S_IDLE = 2'd0;
	localparam [1:0] S_COUNT = 2'd1;
	localparam [1:0] S_DROP = 2'd2;
	localparam [1:0] S_RESP = 2'd3;

	reg ctrl_en = 1'b1;
	reg req = 1'b0;
	reg [1:0] rd_state = 2'd0;

	(* ASYNC_REG = "TRUE" *) reg en_meta = 1'b1;
	(* ASYNC_REG = "TRUE" *) reg en_sync = 1'b1;
	(* ASYNC_REG = "TRUE" *) reg req_meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg req_sync = 1'b0;
	reg got = 1'b0;
	reg [7:0] edge_cnt = 8'd0;
	reg [7:0] snap = 8'd0;
	(* ASYNC_REG = "TRUE" *) reg got_meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg got_sync = 1'b0;

	assign fsync_en = en_sync;

	always @(posedge fclk) begin
		en_meta <= ctrl_en;
		en_sync <= en_meta;
		req_meta <= req;
		req_sync <= req_meta;
		if (req_sync && !got) begin
			snap <= edge_cnt;
			edge_cnt <= mon_rise ? 8'd1 : 8'd0;
			got <= 1'b1;
		end else if (!req_sync) begin
			got <= 1'b0;
			if (mon_rise && edge_cnt != 8'hff)
				edge_cnt <= edge_cnt + 8'd1;
		end else if (mon_rise && edge_cnt != 8'hff) begin
			edge_cnt <= edge_cnt + 8'd1;
		end
	end

	always @(posedge s_axi_aclk) begin
		got_meta <= got;
		got_sync <= got_meta;
		if (!s_axi_aresetn) begin
			ctrl_en <= 1'b1;
			s_axi_awready <= 1'b0;
			s_axi_wready <= 1'b0;
			s_axi_bvalid <= 1'b0;
			s_axi_bresp <= 2'b00;
		end else begin
			s_axi_awready <= !s_axi_bvalid;
			s_axi_wready <= !s_axi_bvalid;
			if (s_axi_awready && s_axi_awvalid &&
			    s_axi_wready && s_axi_wvalid && !s_axi_bvalid) begin
				if (s_axi_awaddr[7:0] == 8'h00 && s_axi_wstrb[0])
					ctrl_en <= s_axi_wdata[0];
				s_axi_bresp <= 2'b00;
				s_axi_bvalid <= 1'b1;
				s_axi_awready <= 1'b0;
				s_axi_wready <= 1'b0;
			end else if (s_axi_bvalid && s_axi_bready) begin
				s_axi_bvalid <= 1'b0;
			end
		end
	end

	always @(posedge s_axi_aclk) begin
		if (!s_axi_aresetn) begin
			rd_state <= S_IDLE;
			req <= 1'b0;
			s_axi_arready <= 1'b0;
			s_axi_rvalid <= 1'b0;
			s_axi_rdata <= 32'd0;
			s_axi_rresp <= 2'b00;
		end else begin
			case (rd_state)
			S_IDLE: begin
				s_axi_arready <= 1'b1;
				if (s_axi_arready && s_axi_arvalid) begin
					s_axi_arready <= 1'b0;
					if (s_axi_araddr[7:0] == 8'h04) begin
						req <= 1'b1;
						rd_state <= S_COUNT;
					end else begin
						s_axi_rdata <= (s_axi_araddr[7:0] == 8'h00) ?
							{31'd0, ctrl_en} : 32'd0;
						s_axi_rresp <= 2'b00;
						s_axi_rvalid <= 1'b1;
						rd_state <= S_RESP;
					end
				end
			end
			S_COUNT: begin
				if (got_sync) begin
					s_axi_rdata <= {24'd0, snap};
					s_axi_rresp <= 2'b00;
					req <= 1'b0;
					rd_state <= S_DROP;
				end
			end
			S_DROP: begin
				if (!got_sync) begin
					s_axi_rvalid <= 1'b1;
					rd_state <= S_RESP;
				end
			end
			default: begin
				if (s_axi_rvalid && s_axi_rready) begin
					s_axi_rvalid <= 1'b0;
					rd_state <= S_IDLE;
				end
			end
			endcase
		end
	end
endmodule
