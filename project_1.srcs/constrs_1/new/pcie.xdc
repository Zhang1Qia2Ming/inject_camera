# PCIe Gen3 x4 on the injection card, plus the 200 MHz board clock.
# One LOC per GTH lane. Package pins are the ones already used on this board.

set_property PACKAGE_PIN H8 [get_ports pcie_rst_n]
set_property IOSTANDARD LVCMOS12 [get_ports pcie_rst_n]

set_property PACKAGE_PIN Y6 [get_ports {pcie_ref_clk_p[0]}]
set_property PACKAGE_PIN Y5 [get_ports {pcie_ref_clk_n[0]}]

# Pin every PCIe GT and clock primitive to the locations proven by the
# hardware-working RAW12 image.  The implementation otherwise moves several
# BUFG_GT resources even though the logical XDMA configuration is unchanged.
set_property LOC GTHE4_CHANNEL_X0Y4 [get_cells -hierarchical -regexp {.*gen_gthe4_channel_inst\[0\]\.GTHE4_CHANNEL_PRIM_INST$}]
set_property LOC GTHE4_CHANNEL_X0Y5 [get_cells -hierarchical -regexp {.*gen_gthe4_channel_inst\[1\]\.GTHE4_CHANNEL_PRIM_INST$}]
set_property LOC GTHE4_CHANNEL_X0Y6 [get_cells -hierarchical -regexp {.*gen_gthe4_channel_inst\[2\]\.GTHE4_CHANNEL_PRIM_INST$}]
set_property LOC GTHE4_CHANNEL_X0Y7 [get_cells -hierarchical -regexp {.*gen_gthe4_channel_inst\[3\]\.GTHE4_CHANNEL_PRIM_INST$}]

set_property LOC BUFG_GT_X0Y30 [get_cells -hierarchical -regexp {.*/bufg_gt_sysclk$}]
set_property LOC BUFG_GT_X0Y36 [get_cells -hierarchical -regexp {.*/bufg_gt_coreclk$}]
set_property LOC BUFG_GT_X0Y46 [get_cells -hierarchical -regexp {.*/bufg_gt_intclk$}]
set_property LOC BUFG_GT_X0Y45 [get_cells -hierarchical -regexp {.*/bufg_gt_mcapclk$}]
set_property LOC BUFG_GT_X0Y44 [get_cells -hierarchical -regexp {.*/bufg_gt_pclk$}]
set_property LOC BUFG_GT_X0Y28 [get_cells -hierarchical -regexp {.*gen_cpll_cal_inst\[0\].*bufg_gt_txoutclkmon_inst$}]
set_property LOC BUFG_GT_X0Y39 [get_cells -hierarchical -regexp {.*gen_cpll_cal_inst\[1\].*bufg_gt_txoutclkmon_inst$}]
set_property LOC BUFG_GT_X0Y24 [get_cells -hierarchical -regexp {.*gen_cpll_cal_inst\[2\].*bufg_gt_txoutclkmon_inst$}]
set_property LOC BUFG_GT_X0Y41 [get_cells -hierarchical -regexp {.*gen_cpll_cal_inst\[3\].*bufg_gt_txoutclkmon_inst$}]

set_property PACKAGE_PIN AE5 [get_ports CLK_200m_clk_p]
set_property IOSTANDARD DIFF_SSTL12 [get_ports CLK_200m_clk_p]

# tx4 MAX96712 MFP8, measured 1.8 V, 30 Hz. Bank 45 HD.
set_property PACKAGE_PIN D10 [get_ports fsync_in]
set_property IOSTANDARD LVCMOS18 [get_ports fsync_in]
set_property PULLTYPE PULLDOWN [get_ports fsync_in]
set_false_path -from [get_ports fsync_in]

# The PCIe diagnostic Gray counter crosses from XDMA axi_aclk into PS pl_clk0.
# Only the first ASYNC_REG stage is unconstrained; the second stage remains timed.
set pcie_diag_axi_meta_cells [get_cells -hierarchical -filter \
    {NAME =~ *pcie_diag_0*axi_gray_meta_reg*}]
set_false_path -quiet -to [get_pins -quiet \
    -of_objects $pcie_diag_axi_meta_cells -filter {REF_PIN_NAME == D}]

# Lane 0 status is made persistent in axi_aclk before crossing into pl_clk0.
# Only the first synchronizer stage is exempted from timing.
set pcie_diag_lane_meta_cells [get_cells -hierarchical -filter \
    {NAME =~ *pcie_diag_0*lane_status_meta_reg*}]
set_false_path -quiet -to [get_pins -quiet \
    -of_objects $pcie_diag_lane_meta_cells -filter {REF_PIN_NAME == D}]

# d10's first synchronizer stage crosses unrelated clocks. Vivado's XDC
# reader rejects if/foreach, so each register is named here. 6.667 ns is one
# 150 MHz period; 4.000 ns is one 250 MHz period. The second stage stays timed.
set_max_delay -quiet -datapath_only 6.667 -to [get_pins -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0/inst/phc_meta_reg*/D}]
set_max_delay -quiet -datapath_only 6.667 -to [get_pins -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0/inst/permit_meta_reg*/D}]
set_max_delay -quiet -datapath_only 6.667 -to [get_pins -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0/inst/host_toggle_meta_reg*/D}]
set_max_delay -quiet -datapath_only 4.000 -to [get_pins -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0/inst/record_meta_reg*/D}]
set_max_delay -quiet -datapath_only 4.000 -to [get_pins -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0/inst/edge_tog_meta_reg*/D}]

set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
