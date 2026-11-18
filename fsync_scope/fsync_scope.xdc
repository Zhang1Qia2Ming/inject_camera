create_clock -period 5.000 -name clk200 [get_ports clk_200_p]

set_property PACKAGE_PIN AE5 [get_ports clk_200_p]
set_property PACKAGE_PIN AF5 [get_ports clk_200_n]
set_property IOSTANDARD DIFF_SSTL12 [get_ports clk_200_p]

# Bank 45 HD. The measured high level is 1.8 V.
set_property PACKAGE_PIN D10 [get_ports fsync_in]
set_property IOSTANDARD LVCMOS18 [get_ports fsync_in]
set_property PULLTYPE PULLDOWN [get_ports fsync_in]
set_false_path -from [get_ports fsync_in]
