`timescale 1ns / 1ps

// PS enable stays 1 after reset. The PCIe permit resets to 0.
// UART fsync_stop clears the PS bit and forces this output low.
module fsync_arm (
	input ps_en,
	input pcie_permit,
	output fsync_en
);
	assign fsync_en = ps_en && pcie_permit;
endmodule
