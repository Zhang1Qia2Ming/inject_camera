# Add the D10 frame-sync monitor to design_uyvy only.
set root [file dirname [file normalize [info script]]]
open_project [file join $root project_1.xpr]
set bd [get_files -quiet design_uyvy.bd]
if {$bd eq ""} {
  error "design_uyvy.bd is missing"
}
open_bd_design $bd

set src [file join $root project_1.srcs sources_1 new fsync_mon.v]
if {[llength [get_files -quiet fsync_mon.v]] == 0} {
  add_files -fileset sources_1 $src
}
update_compile_order -fileset sources_1

if {[llength [get_bd_ports -quiet fsync_in]] == 0} {
  create_bd_port -dir I fsync_in
}
if {[llength [get_bd_cells -quiet fsync_mon_0]] == 0} {
  create_bd_cell -type module -reference fsync_mon fsync_mon_0
}
if {[llength [get_bd_cells -quiet ila_fsync]] == 0} {
  set ila [create_bd_cell -type ip -vlnv xilinx.com:ip:ila:6.2 ila_fsync]
  set_property -dict [list \
    CONFIG.C_NUM_OF_PROBES {2} \
    CONFIG.C_DATA_DEPTH {4096} \
    CONFIG.C_PROBE0_WIDTH {1} \
    CONFIG.C_PROBE1_WIDTH {24} \
    CONFIG.C_INPUT_PIPE_STAGES {0} \
  ] $ila
}

connect_bd_net [get_bd_pins fsync_mon_0/clk] [get_bd_pins clk_wiz_0/clk_out2]
connect_bd_net [get_bd_pins fsync_mon_0/fsync_in] [get_bd_ports fsync_in]
connect_bd_net [get_bd_pins ila_fsync/clk] [get_bd_pins fsync_mon_0/sample_clk]
connect_bd_net [get_bd_pins ila_fsync/probe0] [get_bd_pins fsync_mon_0/fsync_sync]
connect_bd_net [get_bd_pins ila_fsync/probe1] [get_bd_pins fsync_mon_0/period_cycles]

validate_bd_design
save_bd_design
puts "FSYNC_MON_ADDED part=[get_property PART [current_project]] port=fsync_in pin=D10 ila=ila_fsync depth=4096"
close_project
