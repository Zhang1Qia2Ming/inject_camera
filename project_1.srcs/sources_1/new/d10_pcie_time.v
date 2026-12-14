`timescale 1ns / 1ps

// Edge time for the host. fclk is the pixel clock that already produces
// mon_rise (150 MHz). The rate is measured from two host writes, so the
// host does not assume this frequency.
//
// PS byte offsets at 0x80050000:
//   0x00/0x04 latest write counter, 0x08/0x0C its gPTP time
//   0x10/0x14 previous write counter, 0x18/0x1C its gPTP time
//   0x20/0x24 edge counter, 0x28 edge sequence, 0x2C write count
//   0x30 C2H beats accepted by XDMA
//   0x40..0x4C the record registers. Each D10 rising edge drives one beat
// once that record is non-zero. tvalid and tlast rise together while
// tready is still 0 and stay stable until that one handshake. An edge
// while tvalid is already 1 is dropped.
// Host BAR: 0x00 gPTP low, 0x04 gPTP high (the high write latches).
// Host BAR 0x08 bit 0 is the PCIe frame permit. Reset is 0. Reads stay 0.
module d10_pcie_time (
	input fclk,
	(* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 fresetn RST" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME fresetn, POLARITY ACTIVE_LOW" *)
	input fresetn,

	(* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 pcie_aclk CLK" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME pcie_aclk, ASSOCIATED_BUSIF S_AXI_PCIE:M_AXIS_C2H, ASSOCIATED_RESET pcie_aresetn" *)
	input pcie_aclk,
	(* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 pcie_aresetn RST" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME pcie_aresetn, POLARITY ACTIVE_LOW" *)
	input pcie_aresetn,

	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE AWADDR" *)
	input [31:0] s_axi_pcie_awaddr,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE AWVALID" *)
	input s_axi_pcie_awvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE AWREADY" *)
	output reg s_axi_pcie_awready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE WDATA" *)
	input [31:0] s_axi_pcie_wdata,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE WSTRB" *)
	input [3:0] s_axi_pcie_wstrb,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE WVALID" *)
	input s_axi_pcie_wvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE WREADY" *)
	output reg s_axi_pcie_wready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE BRESP" *)
	output reg [1:0] s_axi_pcie_bresp,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE BVALID" *)
	output reg s_axi_pcie_bvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE BREADY" *)
	input s_axi_pcie_bready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE ARADDR" *)
	input [31:0] s_axi_pcie_araddr,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE ARVALID" *)
	input s_axi_pcie_arvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE ARREADY" *)
	output reg s_axi_pcie_arready,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE RDATA" *)
	output reg [31:0] s_axi_pcie_rdata,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE RRESP" *)
	output reg [1:0] s_axi_pcie_rresp,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE RVALID" *)
	output reg s_axi_pcie_rvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_PCIE RREADY" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_PCIE, DATA_WIDTH 32, PROTOCOL AXI4LITE, ADDR_WIDTH 16" *)
	input s_axi_pcie_rready,

	input mon_rise,
	output pcie_fsync_permit,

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

	(* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_C2H TDATA" *)
	output reg [127:0] m_axis_c2h_tdata,
	(* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_C2H TKEEP" *)
	output [15:0] m_axis_c2h_tkeep,
	(* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_C2H TLAST" *)
	output reg m_axis_c2h_tlast,
	(* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_C2H TVALID" *)
	output reg m_axis_c2h_tvalid,
	(* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_C2H TREADY" *)
	(* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_C2H, TDATA_NUM_BYTES 16, HAS_TKEEP 1, HAS_TLAST 1" *)
	input m_axis_c2h_tready
);
	assign m_axis_c2h_tkeep = 16'hffff;

	reg [63:0] counter = 64'd0;
	reg [63:0] edge_counter = 64'd0;
	reg [31:0] edge_seq = 32'd0;
	reg [63:0] write_counter = 64'd0;
	reg [63:0] write_phc = 64'd0;
	reg [63:0] prev_counter = 64'd0;
	reg [63:0] prev_phc = 64'd0;
	reg [31:0] write_count = 32'd0;

	reg [31:0] host_low = 32'd0;
	reg [63:0] host_phc = 64'd0;
	reg host_arm = 1'b0;
	reg host_toggle = 1'b0;
	reg pcie_permit = 1'b0;
	reg pcie_aw = 1'b0;
	reg pcie_w = 1'b0;
	reg [7:0] pcie_addr = 8'd0;
	reg [31:0] pcie_data = 32'd0;

	(* ASYNC_REG = "TRUE" *) reg permit_meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg permit_sync = 1'b0;
	assign pcie_fsync_permit = permit_sync;

	(* ASYNC_REG = "TRUE" *) reg host_toggle_meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg host_toggle_sync = 1'b0;
	reg host_toggle_seen = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg [63:0] phc_meta = 64'd0;
	reg [63:0] phc_sync = 64'd0;

	reg ps_aw = 1'b0;
	reg ps_w = 1'b0;
	reg [7:0] ps_addr = 8'd0;
	reg [31:0] ps_data = 32'd0;
	reg [3:0] ps_strb = 4'd0;

	reg [127:0] record = 128'd0;
	(* ASYNC_REG = "TRUE" *) reg edge_tog_meta = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg edge_tog_sync = 1'b0;
	reg edge_tog_seen = 1'b0;
	(* ASYNC_REG = "TRUE" *) reg [127:0] record_meta = 128'd0;
	reg [127:0] record_sync = 128'd0;
	reg [31:0] c2h_accept = 32'd0;

	always @(posedge fclk) begin
		if (!fresetn) begin
			counter <= 64'd0;
			edge_seq <= 32'd0;
			permit_meta <= 1'b0;
			permit_sync <= 1'b0;
		end else begin
			counter <= counter + 64'd1;
			permit_meta <= pcie_permit;
			permit_sync <= permit_meta;
			if (mon_rise) begin
				edge_counter <= counter;
				edge_seq <= edge_seq + 32'd1;
			end
		end
	end

	wire pcie_aw_hs = s_axi_pcie_awready && s_axi_pcie_awvalid;
	wire pcie_w_hs = s_axi_pcie_wready && s_axi_pcie_wvalid;
	wire [7:0] pcie_addr_now = pcie_aw ? pcie_addr : s_axi_pcie_awaddr[7:0];
	wire [31:0] pcie_data_now = pcie_w ? pcie_data : s_axi_pcie_wdata;

	always @(posedge pcie_aclk) begin
		if (!pcie_aresetn) begin
			s_axi_pcie_awready <= 1'b0;
			s_axi_pcie_wready <= 1'b0;
			s_axi_pcie_bvalid <= 1'b0;
			s_axi_pcie_bresp <= 2'b00;
			s_axi_pcie_arready <= 1'b0;
			s_axi_pcie_rvalid <= 1'b0;
			s_axi_pcie_rresp <= 2'b00;
			s_axi_pcie_rdata <= 32'd0;
			pcie_aw <= 1'b0;
			pcie_w <= 1'b0;
			host_arm <= 1'b0;
			host_toggle <= 1'b0;
			pcie_permit <= 1'b0;
		end else begin
			// Ready falls in the handshake cycle. Leaving it high while
			// bvalid/rvalid is set lets the master retire the next beat
			// before this slave has captured it.
			if (host_arm) begin
				host_toggle <= ~host_toggle;
				host_arm <= 1'b0;
			end
			if (s_axi_pcie_bvalid) begin
				s_axi_pcie_awready <= 1'b0;
				s_axi_pcie_wready <= 1'b0;
				if (s_axi_pcie_bready) begin
					s_axi_pcie_bvalid <= 1'b0;
					s_axi_pcie_awready <= 1'b1;
					s_axi_pcie_wready <= 1'b1;
				end
			end else if ((pcie_aw || pcie_aw_hs) && (pcie_w || pcie_w_hs)) begin
				if (pcie_addr_now == 8'h00)
					host_low <= pcie_data_now;
				if (pcie_addr_now == 8'h04) begin
					host_phc <= {pcie_data_now, host_low};
					host_arm <= 1'b1;
				end
				if (pcie_addr_now == 8'h08)
					pcie_permit <= pcie_data_now[0];
				s_axi_pcie_bvalid <= 1'b1;
				s_axi_pcie_bresp <= 2'b00;
				pcie_aw <= 1'b0;
				pcie_w <= 1'b0;
				s_axi_pcie_awready <= 1'b0;
				s_axi_pcie_wready <= 1'b0;
			end else begin
				if (pcie_aw_hs) begin
					pcie_addr <= s_axi_pcie_awaddr[7:0];
					pcie_aw <= 1'b1;
					s_axi_pcie_awready <= 1'b0;
				end else if (!pcie_aw) begin
					s_axi_pcie_awready <= 1'b1;
				end
				if (pcie_w_hs) begin
					pcie_data <= s_axi_pcie_wdata;
					pcie_w <= 1'b1;
					s_axi_pcie_wready <= 1'b0;
				end else if (!pcie_w) begin
					s_axi_pcie_wready <= 1'b1;
				end
			end
			if (s_axi_pcie_rvalid) begin
				if (s_axi_pcie_rready) begin
					s_axi_pcie_rvalid <= 1'b0;
					s_axi_pcie_arready <= 1'b1;
				end else begin
					s_axi_pcie_arready <= 1'b0;
				end
			end else if (s_axi_pcie_arready && s_axi_pcie_arvalid) begin
				s_axi_pcie_rdata <= 32'd0;
				s_axi_pcie_rvalid <= 1'b1;
				s_axi_pcie_rresp <= 2'b00;
				s_axi_pcie_arready <= 1'b0;
			end else begin
				s_axi_pcie_arready <= 1'b1;
			end
		end
	end

	always @(posedge fclk) begin
		phc_meta <= host_phc;
		phc_sync <= phc_meta;
		host_toggle_meta <= host_toggle;
		host_toggle_sync <= host_toggle_meta;
		if (!fresetn) begin
			host_toggle_seen <= 1'b0;
			write_count <= 32'd0;
		end else if (host_toggle_sync != host_toggle_seen) begin
			host_toggle_seen <= host_toggle_sync;
			prev_counter <= write_counter;
			prev_phc <= write_phc;
			write_counter <= counter;
			write_phc <= phc_sync;
			write_count <= write_count + 32'd1;
		end
	end

	wire ps_aw_hs = s_axi_awready && s_axi_awvalid;
	wire ps_w_hs = s_axi_wready && s_axi_wvalid;
	wire [7:0] ps_addr_now = ps_aw ? ps_addr : s_axi_awaddr[7:0];
	wire [31:0] ps_data_now = ps_w ? ps_data : s_axi_wdata;
	wire [3:0] ps_strb_now = ps_w ? ps_strb : s_axi_wstrb;

	always @(posedge s_axi_aclk) begin
		if (!s_axi_aresetn) begin
			s_axi_awready <= 1'b0;
			s_axi_wready <= 1'b0;
			s_axi_bvalid <= 1'b0;
			s_axi_bresp <= 2'b00;
			s_axi_arready <= 1'b0;
			s_axi_rvalid <= 1'b0;
			s_axi_rresp <= 2'b00;
			s_axi_rdata <= 32'd0;
			ps_aw <= 1'b0;
			ps_w <= 1'b0;
		end else begin
			// Address and data are different AXI channels. The interconnect
			// can handshake them on different cycles. Each one is stored,
			// and the response waits until both have arrived.
			if (s_axi_bvalid) begin
				s_axi_awready <= 1'b0;
				s_axi_wready <= 1'b0;
				if (s_axi_bready) begin
					s_axi_bvalid <= 1'b0;
					s_axi_awready <= 1'b1;
					s_axi_wready <= 1'b1;
				end
			end else if ((ps_aw || ps_aw_hs) && (ps_w || ps_w_hs)) begin
				if (|ps_strb_now) begin
					case (ps_addr_now)
						8'h40: record[31:0] <= ps_data_now;
						8'h44: record[63:32] <= ps_data_now;
						8'h48: record[95:64] <= ps_data_now;
						8'h4C: record[127:96] <= ps_data_now;
						default: ;
					endcase
				end
				s_axi_bvalid <= 1'b1;
				s_axi_bresp <= 2'b00;
				ps_aw <= 1'b0;
				ps_w <= 1'b0;
				s_axi_awready <= 1'b0;
				s_axi_wready <= 1'b0;
			end else begin
				if (ps_aw_hs) begin
					ps_addr <= s_axi_awaddr[7:0];
					ps_aw <= 1'b1;
					s_axi_awready <= 1'b0;
				end else if (!ps_aw) begin
					s_axi_awready <= 1'b1;
				end
				if (ps_w_hs) begin
					ps_data <= s_axi_wdata;
					ps_strb <= s_axi_wstrb;
					ps_w <= 1'b1;
					s_axi_wready <= 1'b0;
				end else if (!ps_w) begin
					s_axi_wready <= 1'b1;
				end
			end
			if (s_axi_rvalid) begin
				if (s_axi_rready) begin
					s_axi_rvalid <= 1'b0;
					s_axi_arready <= 1'b1;
				end else begin
					s_axi_arready <= 1'b0;
				end
			end else if (s_axi_arready && s_axi_arvalid) begin
				case (s_axi_araddr[7:0])
					8'h00: s_axi_rdata <= write_counter[31:0];
					8'h04: s_axi_rdata <= write_counter[63:32];
					8'h08: s_axi_rdata <= write_phc[31:0];
					8'h0C: s_axi_rdata <= write_phc[63:32];
					8'h10: s_axi_rdata <= prev_counter[31:0];
					8'h14: s_axi_rdata <= prev_counter[63:32];
					8'h18: s_axi_rdata <= prev_phc[31:0];
					8'h1C: s_axi_rdata <= prev_phc[63:32];
					8'h20: s_axi_rdata <= edge_counter[31:0];
					8'h24: s_axi_rdata <= edge_counter[63:32];
					8'h28: s_axi_rdata <= edge_seq;
					8'h2C: s_axi_rdata <= write_count;
					8'h30: s_axi_rdata <= c2h_accept;
					default: s_axi_rdata <= 32'd0;
				endcase
				s_axi_rvalid <= 1'b1;
				s_axi_rresp <= 2'b00;
				s_axi_arready <= 1'b0;
			end else begin
				s_axi_arready <= 1'b1;
			end
		end
	end

	always @(posedge pcie_aclk) begin
		record_meta <= record;
		record_sync <= record_meta;
		edge_tog_meta <= edge_seq[0];
		edge_tog_sync <= edge_tog_meta;
		if (!pcie_aresetn) begin
			edge_tog_seen <= 1'b0;
			m_axis_c2h_tvalid <= 1'b0;
			m_axis_c2h_tlast <= 1'b0;
			m_axis_c2h_tdata <= 128'd0;
			c2h_accept <= 32'd0;
		end else begin
			if (m_axis_c2h_tvalid && m_axis_c2h_tready) begin
				c2h_accept <= c2h_accept + 32'd1;
				m_axis_c2h_tvalid <= 1'b0;
				m_axis_c2h_tlast <= 1'b0;
			end
			// One beat per rising edge. edge_seq[0] stays at the new level
			// until the next edge, so the 250 MHz side cannot miss it.
			// A zero record is not presented: tvalid would then stay high
			// until the host reads, and a later real record could not
			// replace it. tdata, tvalid and tlast stay unchanged until the
			// handshake. An edge while tvalid is already 1 is dropped.
			if (edge_tog_sync != edge_tog_seen) begin
				edge_tog_seen <= edge_tog_sync;
				if (!m_axis_c2h_tvalid && record_sync != 128'd0) begin
					m_axis_c2h_tdata <= record_sync;
					m_axis_c2h_tvalid <= 1'b1;
					m_axis_c2h_tlast <= 1'b1;
				end
			end
		end
	end
endmodule
