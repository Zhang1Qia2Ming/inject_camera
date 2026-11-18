set root [file dirname [file normalize [info script]]]
set src [file dirname $root]
create_project -force fsync_scope [file join $root proj] -part xczu4ev-sfvc784-2-i
add_files [file join $src project_1.srcs sources_1 new fsync_mon.v]
add_files [file join $root fsync_scope_top.v]
add_files -fileset constrs_1 [file join $root fsync_scope.xdc]
set_property top fsync_scope_top [current_fileset]
create_ip -name ila -vendor xilinx.com -library ip -version 6.2 -module_name ila_fsync
set_property -dict [list \
  CONFIG.C_NUM_OF_PROBES {2} \
  CONFIG.C_DATA_DEPTH {4096} \
  CONFIG.C_PROBE0_WIDTH {1} \
  CONFIG.C_PROBE1_WIDTH {24} \
  CONFIG.C_INPUT_PIPE_STAGES {0} \
  CONFIG.C_EN_STRG_QUAL {0} \
] [get_ips ila_fsync]
generate_target all [get_ips ila_fsync]
synth_ip [get_ips ila_fsync]
launch_runs synth_1 -jobs 2
wait_on_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 2
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
puts "FSYNC_SCOPE_STATUS $status"
puts "FSYNC_SCOPE_WNS [get_property STATS.WNS [get_runs impl_1]]"
puts "FSYNC_SCOPE_BIT [file join $root proj fsync_scope.runs impl_1 fsync_scope_top.bit]"
if {![string match "*Complete*" $status]} {
  error "fsync scope implementation did not complete: $status"
}
close_project
