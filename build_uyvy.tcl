# Build the independent UYVY422 implementation without overwriting RAW12 runs.

set root [file dirname [file normalize [info script]]]
open_project [file join $root project_1.xpr]

set bd [get_files -quiet design_uyvy.bd]
if {$bd eq ""} {
  error "design_uyvy.bd is missing; run create_uyvy_bd.tcl first"
}

# D10 stays a PL permit. Do not drive XDMA usr_irq from it. The A53 switch
# and the pre-switch edge counter live in fsync_ctrl at 0x80040000.
set fsync_ctrl_v [file join $root project_1.srcs sources_1 new fsync_ctrl.v]
if {[llength [get_files -quiet -of_objects [get_filesets sources_1] */fsync_ctrl.v]] == 0} {
  add_files -fileset sources_1 $fsync_ctrl_v
}
update_compile_order -fileset sources_1
update_ip_catalog -rebuild -scan_changes
open_bd_design $bd

foreach ip_pat {design_uyvy_mipi_gen_0_* design_uyvy_fsync_ctrl_0_*} {
  set ips [get_ips -quiet $ip_pat]
  if {[llength $ips] > 0} {
    upgrade_ip $ips
  }
}
if {[llength [get_bd_pins -quiet mipi_gen_0/fsync_en]] == 0 ||
    [llength [get_bd_pins -quiet mipi_gen_0/fsync_mon_rise]] == 0} {
  error "UYVY fsync switch verification failed: mipi_gen_0 is missing fsync_en or fsync_mon_rise"
}

set req_pin [get_bd_pins xdma_0/usr_irq_req]
set req_net [get_bd_nets -quiet -of_objects $req_pin]
if {[llength [get_bd_cells -quiet xlconstant_usr_irq_0]] == 0} {
  set const_cell [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_usr_irq_0]
  set_property -dict [list CONFIG.CONST_WIDTH {4} CONFIG.CONST_VAL {0}] $const_cell
}
set const_net [get_bd_nets -quiet -of_objects [get_bd_pins xlconstant_usr_irq_0/dout]]
if {$req_net eq "" || $const_net eq "" || $req_net ne $const_net} {
  if {$req_net ne ""} {
    disconnect_bd_net $req_net $req_pin
  }
  connect_bd_net [get_bd_pins xlconstant_usr_irq_0/dout] $req_pin
  puts "UYVY_FSYNC_IRQ_TIED_OFF"
} else {
  puts "UYVY_FSYNC_IRQ_ALREADY_TIED_OFF"
}
set ack_pin [get_bd_pins xdma_0/usr_irq_ack]
set ack_net [get_bd_nets -quiet -of_objects $ack_pin]
if {$ack_net ne ""} {
  disconnect_bd_net $ack_net $ack_pin
}
set irq_ack [get_bd_pins -quiet fsync_irq_0/usr_irq_ack]
if {$irq_ack ne ""} {
  set irq_ack_net [get_bd_nets -quiet -of_objects $irq_ack]
  set irq_zero_net [get_bd_nets -quiet -of_objects [get_bd_pins xlconstant_usr_irq_0/dout]]
  if {$irq_ack_net eq "" || $irq_zero_net eq "" || $irq_ack_net ne $irq_zero_net} {
    if {$irq_ack_net ne ""} {
      disconnect_bd_net $irq_ack_net $irq_ack
    }
    connect_bd_net [get_bd_pins xlconstant_usr_irq_0/dout] $irq_ack
  }
}

if {[llength [get_bd_cells -quiet fsync_ctrl_0]] == 0} {
  create_bd_cell -type module -reference fsync_ctrl fsync_ctrl_0
}
set uyvy_mi [get_property CONFIG.NUM_MI [get_bd_cells axi_interconnect_0]]
if {$uyvy_mi != 9 && $uyvy_mi != 10} {
  error "UYVY fsync switch verification failed: axi_interconnect_0 NUM_MI is $uyvy_mi"
}
proc uyvy_join {src dst} {
  set src_pin [get_bd_pins $src]
  set dst_pin [get_bd_pins $dst]
  if {[llength $src_pin] == 0 || [llength $dst_pin] == 0} {
    error "UYVY join missing pin $src or $dst"
  }
  set src_net [get_bd_nets -quiet -of_objects $src_pin]
  set dst_net [get_bd_nets -quiet -of_objects $dst_pin]
  puts "UYVY_JOIN $src net=$src_net -> $dst net=$dst_net"
  if {$src_net ne "" && $dst_net ne "" && $src_net eq $dst_net} {
    return
  }
  if {$dst_net ne ""} {
    disconnect_bd_net $dst_net $dst_pin
  }
  connect_bd_net $src_pin $dst_pin
}
set ctrl_intf [get_bd_intf_pins -quiet fsync_ctrl_0/S_AXI]
set ic_intf [get_bd_intf_pins -quiet axi_interconnect_0/M04_AXI]
if {$ctrl_intf eq "" || $ic_intf eq ""} {
  error "UYVY fsync switch verification failed: S_AXI or M04_AXI is missing"
}
set ctrl_net [get_bd_intf_nets -quiet -of_objects $ctrl_intf]
set ic_net [get_bd_intf_nets -quiet -of_objects $ic_intf]
if {$ctrl_net eq "" || $ctrl_net ne $ic_net} {
  if {$ctrl_net ne ""} {
    disconnect_bd_intf_net $ctrl_net $ctrl_intf
  }
  connect_bd_intf_net $ic_intf $ctrl_intf
}
uyvy_join axi_interconnect_0/M08_ACLK axi_interconnect_0/M04_ACLK
uyvy_join axi_interconnect_0/M08_ARESETN axi_interconnect_0/M04_ARESETN
uyvy_join axi_interconnect_0/M08_ACLK fsync_ctrl_0/s_axi_aclk
uyvy_join axi_interconnect_0/M08_ARESETN fsync_ctrl_0/s_axi_aresetn
uyvy_join mipi_gen_0/clk fsync_ctrl_0/fclk
uyvy_join mipi_gen_0/fsync_mon_rise fsync_ctrl_0/mon_rise
uyvy_join fsync_ctrl_0/fsync_en mipi_gen_0/fsync_en

set ctrl_seg [get_bd_addr_segs -quiet fsync_ctrl_0/S_AXI/*]
puts "UYVY_FSYNC_SEG_BEFORE $ctrl_seg"
if {[llength $ctrl_seg] == 0} {
  error "UYVY fsync switch verification failed: fsync_ctrl has no address segment"
}
assign_bd_address -offset 0x80040000 -range 0x00010000 \
  -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
  $ctrl_seg -force
validate_bd_design
save_bd_design
set ctrl_offset ""
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces zynq_ultra_ps_e_0/Data]] {
  if {[string match *fsync_ctrl* $seg]} {
    set ctrl_offset [get_property OFFSET $seg]
    puts "UYVY_FSYNC_SEG_AFTER $seg offset=$ctrl_offset"
  }
}
set ctrl_offset_norm [format 0x%08x [expr {$ctrl_offset & 0xffffffff}]]
if {$ctrl_offset_norm ne "0x80040000"} {
  error "UYVY fsync switch verification failed: fsync_ctrl offset is $ctrl_offset"
}
set tied_net [get_bd_nets -quiet -of_objects [get_bd_pins xdma_0/usr_irq_req]]
set zero_net [get_bd_nets -quiet -of_objects [get_bd_pins xlconstant_usr_irq_0/dout]]
if {$tied_net eq "" || $tied_net ne $zero_net} {
  error "UYVY fsync switch verification failed: usr_irq_req is not tied to 0"
}
puts "UYVY_FSYNC_CTRL_WIRED offset=$ctrl_offset_norm"

set d10_v [file join $root project_1.srcs sources_1 new d10_pcie_time.v]
if {[llength [get_files -quiet -of_objects [get_filesets sources_1] */d10_pcie_time.v]] == 0} {
  add_files -fileset sources_1 $d10_v
}
set arm_v [file join $root project_1.srcs sources_1 new fsync_arm.v]
if {[llength [get_files -quiet -of_objects [get_filesets sources_1] */fsync_arm.v]] == 0} {
  add_files -fileset sources_1 $arm_v
}
update_compile_order -fileset sources_1
update_ip_catalog -rebuild -scan_changes
if {[llength [get_bd_cells -quiet d10_pcie_time_0]] != 0} {
  delete_bd_objs [get_bd_cells d10_pcie_time_0]
}
create_bd_cell -type module -reference d10_pcie_time d10_pcie_time_0
if {[llength [get_bd_pins -quiet d10_pcie_time_0/pcie_fsync_permit]] == 0} {
  error "d10_pcie_time_0 was created without pcie_fsync_permit"
}
if {[get_property CONFIG.NUM_MI [get_bd_cells axi_interconnect_0]] != 10} {
  set_property CONFIG.NUM_MI {10} [get_bd_cells axi_interconnect_0]
}
uyvy_join zynq_ultra_ps_e_0/pl_clk0 axi_interconnect_0/M09_ACLK
uyvy_join proc_sys_reset_100m/peripheral_aresetn axi_interconnect_0/M09_ARESETN
uyvy_join zynq_ultra_ps_e_0/pl_clk0 d10_pcie_time_0/s_axi_aclk
uyvy_join proc_sys_reset_100m/peripheral_aresetn d10_pcie_time_0/s_axi_aresetn
uyvy_join mipi_gen_0/clk d10_pcie_time_0/fclk
uyvy_join proc_sys_reset_mipi/peripheral_aresetn d10_pcie_time_0/fresetn
uyvy_join mipi_gen_0/fsync_mon_rise d10_pcie_time_0/mon_rise
set d10_intf [get_bd_intf_pins d10_pcie_time_0/S_AXI]
set d10_ic [get_bd_intf_pins axi_interconnect_0/M09_AXI]
set d10_net [get_bd_intf_nets -quiet -of_objects $d10_intf]
set d10_ic_net [get_bd_intf_nets -quiet -of_objects $d10_ic]
if {$d10_net eq "" || $d10_net ne $d10_ic_net} {
  if {$d10_net ne ""} {
    disconnect_bd_intf_net $d10_net $d10_intf
  }
  connect_bd_intf_net $d10_ic $d10_intf
}
set d10_seg [get_bd_addr_segs -quiet d10_pcie_time_0/S_AXI/*]
if {[llength $d10_seg] == 0} {
  error "d10_pcie_time has no PS address segment"
}
assign_bd_address -offset 0x80050000 -range 0x00010000 \
  -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
  $d10_seg -force

set_property CONFIG.axilite_master_en {true} [get_bd_cells xdma_0]
# The host bridge window is 1 MB. A 1 MB AXI-Lite BAR consumes it and leaves
# the 64 KB XDMA config BAR unassigned, so the driver never creates H2C nodes.
set_property CONFIG.axilite_master_size {64} [get_bd_cells xdma_0]
set_property CONFIG.axilite_master_scale {Kilobytes} [get_bd_cells xdma_0]
uyvy_join xdma_0/axi_aclk d10_pcie_time_0/pcie_aclk
uyvy_join xdma_0/axi_aresetn d10_pcie_time_0/pcie_aresetn
set pcie_intf [get_bd_intf_pins d10_pcie_time_0/S_AXI_PCIE]
set xdma_lite [get_bd_intf_pins xdma_0/M_AXI_LITE]
set pcie_net [get_bd_intf_nets -quiet -of_objects $pcie_intf]
set lite_net [get_bd_intf_nets -quiet -of_objects $xdma_lite]
if {$pcie_net eq "" || $pcie_net ne $lite_net} {
  if {$pcie_net ne ""} {
    disconnect_bd_intf_net $pcie_net $pcie_intf
  }
  connect_bd_intf_net $xdma_lite $pcie_intf
}
assign_bd_address -offset 0x00000000 -range 0x00010000 \
  -target_address_space [get_bd_addr_spaces xdma_0/M_AXI_LITE] \
  [get_bd_addr_segs d10_pcie_time_0/S_AXI_PCIE/*] -force
set pcie_bar_range ""
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces xdma_0/M_AXI_LITE]] {
  if {[string match *d10_pcie_time* $seg]} {
    set pcie_bar_range [get_property RANGE $seg]
    puts "UYVY_D10_PCIE_BAR $seg range=$pcie_bar_range offset=[get_property OFFSET $seg]"
  }
}
if {$pcie_bar_range ne "64K" && $pcie_bar_range ne "0x00010000"} {
  error "d10 PCIe BAR range is $pcie_bar_range"
}

set c2h_valid [get_bd_pins xdma_0/s_axis_c2h_tvalid_0]
set c2h_net [get_bd_nets -quiet -of_objects $c2h_valid]
if {$c2h_net ne ""} {
  disconnect_bd_net $c2h_net $c2h_valid
  set c2h_last [get_bd_pins xdma_0/s_axis_c2h_tlast_0]
  set c2h_last_net [get_bd_nets -quiet -of_objects $c2h_last]
  if {$c2h_last_net ne ""} {
    disconnect_bd_net $c2h_last_net $c2h_last
  }
}
uyvy_join d10_pcie_time_0/m_axis_c2h_tvalid xdma_0/s_axis_c2h_tvalid_0
uyvy_join d10_pcie_time_0/m_axis_c2h_tlast xdma_0/s_axis_c2h_tlast_0
uyvy_join d10_pcie_time_0/m_axis_c2h_tdata xdma_0/s_axis_c2h_tdata_0
uyvy_join xdma_0/s_axis_c2h_tready_0 d10_pcie_time_0/m_axis_c2h_tready
if {[llength [get_bd_pins -quiet xdma_0/s_axis_c2h_tkeep_0]] != 0} {
  uyvy_join d10_pcie_time_0/m_axis_c2h_tkeep xdma_0/s_axis_c2h_tkeep_0
}
puts "UYVY_D10_PCIE_TIME_WIRED"

if {[llength [get_bd_cells -quiet fsync_arm_0]] != 0} {
  delete_bd_objs [get_bd_cells fsync_arm_0]
}
create_bd_cell -type module -reference fsync_arm fsync_arm_0
set mipi_en [get_bd_pins mipi_gen_0/fsync_en]
set mipi_en_net [get_bd_nets -quiet -of_objects $mipi_en]
if {$mipi_en_net ne ""} {
  disconnect_bd_net $mipi_en_net $mipi_en
}
uyvy_join fsync_ctrl_0/fsync_en fsync_arm_0/ps_en
uyvy_join d10_pcie_time_0/pcie_fsync_permit fsync_arm_0/pcie_permit
uyvy_join fsync_arm_0/fsync_en mipi_gen_0/fsync_en
puts "UYVY_FSYNC_ARM_WIRED"

# Module-reference OOC runs are not invalidated reliably when their RTL
# changes. Reset every mipi_gen OOC run so implementation cannot reuse an
# older netlist. The live cell is design_uyvy_mipi_gen_0_2.
foreach mipi_gen_run [get_runs -quiet design_uyvy_mipi_gen_0_*_synth_1] {
  reset_run $mipi_gen_run
  puts "UYVY_MIPI_GEN_OOC_RESET $mipi_gen_run"
}

# Same stale-OOC problem as mipi_gen. The C2H producer lives in this module,
# so an old netlist would ship the previous trigger.
foreach d10_run [get_runs -quiet design_uyvy_d10_pcie_time_0_*_synth_1] {
  reset_run $d10_run
  puts "UYVY_D10_OOC_RESET $d10_run"
}

# The UYVY design has a dedicated ATG register image that enables CSI-2
# line-start/line-end short packets, matching the proven receiver-facing
# packet structure. Invalidate all three generated ATG netlists so an older
# data.coe image cannot survive into implementation.
set atg_image [file join $root project_1.srcs sources_1 coe data_uyvy.coe]
set atg_fd [open $atg_image r]
set atg_contents [read $atg_fd]
close $atg_fd
if {![regexp {memory_initialization_vector\s*=\s*\n[01]+\n00000000000000001110000000011011} $atg_contents]} {
  error "UYVY ATG verification failed: protocol register must be 0xE01B (LS/LE enabled)"
}
puts "UYVY_ATG_VERIFIED protocol_config=0xE01B LS_LE=enabled"
foreach atg_run {
  design_uyvy_axi_traffic_gen_0_0_synth_1
  design_uyvy_axi_traffic_gen_1_0_synth_1
  design_uyvy_axi_traffic_gen_2_0_synth_1
} {
  set run [get_runs -quiet $atg_run]
  if {$run ne ""} {
    reset_run $run
  }
}
generate_target all $bd
foreach d10_run [get_runs -quiet design_uyvy_d10_pcie_time_0_*_synth_1] {
  reset_run $d10_run
  puts "UYVY_D10_OOC_RESET_AFTER_GENERATE $d10_run"
}
set mipi_gen_products [glob -nocomplain [file join $root project_1.srcs sources_1 bd design_uyvy ip design_uyvy_mipi_gen_0_* synth design_uyvy_mipi_gen_0_*.v]]
if {[llength $mipi_gen_products] != 1} {
  error "UYVY fsync verification failed: expected one mipi_gen synth product, found [llength $mipi_gen_products]"
}
set mipi_gen_fd [open [lindex $mipi_gen_products 0] r]
set mipi_gen_src [read $mipi_gen_fd]
close $mipi_gen_fd
if {![string match "*.FSYNC_GATE(1)*" $mipi_gen_src] || ![string match "*.FSYNC_RISE(1)*" $mipi_gen_src]} {
  error "UYVY fsync verification failed: generated mipi_gen does not pass FSYNC_GATE(1) and FSYNC_RISE(1)"
}
if {![string match "*fsync_en*" $mipi_gen_src]} {
  error "UYVY fsync verification failed: generated mipi_gen does not have fsync_en"
}
puts "UYVY_FSYNC_PRODUCT_VERIFIED [lindex $mipi_gen_products 0]"
make_wrapper -files $bd -top -import -force

set source_set [get_filesets sources_1]
set original_top [get_property TOP $source_set]
set_property TOP design_uyvy_wrapper $source_set
update_compile_order -fileset sources_1

# Fail before synthesis if the project no longer resolves to the intended
# three-lane UYVY design.
if {[get_property TOP $source_set] ne "design_uyvy_wrapper"} {
  error "UYVY top verification failed: expected design_uyvy_wrapper"
}
set wrappers [get_files -quiet */design_uyvy_wrapper.v]
if {[llength $wrappers] != 1} {
  error "UYVY top verification failed: wrapper count is [llength $wrappers]"
}
open_bd_design $bd
foreach i {0 1 2} {
  set atg [get_bd_cells axi_traffic_gen_$i]
  set atg_mif [get_property CONFIG.C_ATG_SYSTEM_INIT_DATA_MIF $atg]
  if {![string match "*data_uyvy.coe" $atg_mif]} {
    error "UYVY top verification failed: ATG lane $i uses $atg_mif, expected data_uyvy.coe"
  }
  puts "UYVY_ATG_PATH_VERIFIED lane$i=$atg_mif"
  set lane [get_bd_cells lane_inject_$i]
  if {![string match "*module_ref:lane_inject_uyvy:*" [get_property VLNV $lane]]} {
    error "UYVY top verification failed: lane_inject_$i has wrong module"
  }
  set csi [get_bd_cells mipi_csi2_tx_subsyst_$i]
  if {[get_property CONFIG.C_CSI_DATATYPE $csi] ne "YUV422_8b" ||
      [get_property CONFIG.C_CSI_MAX_BPC $csi] != 8 ||
      [get_property CONFIG.C_CSI_AXIS_TDATA_WIDTH $csi] != 96} {
    error "UYVY top verification failed: CSI lane $i must be YUV422_8b/MAX_BPC8/96-bit"
  }
  set conv [get_bd_cells axis_subset_converter_$i]
  if {[get_property CONFIG.S_TDATA_NUM_BYTES $conv] ne "12" ||
      [get_property CONFIG.M_TDATA_NUM_BYTES $conv] ne "12"} {
    error "UYVY top verification failed: subset lane $i must be 96-bit pass-through"
  }
  set expected_tuser_remap \
    "tuser\[95:70\],6'b0,tuser\[63:16\],9'b0,tuser\[69:64\],tuser\[0\]"
  if {[get_property CONFIG.TUSER_REMAP $conv] ne $expected_tuser_remap} {
    error "UYVY top verification failed: subset lane $i has wrong TUSER remap"
  }
  puts "UYVY_TUSER_REMAP_VERIFIED lane$i DT input\[69:64\] -> PG260\[6:1\]"
}
set generator [get_bd_cells mipi_gen_0]
if {![string match "*module_ref:mipi_gen_uyvy:*" [get_property VLNV $generator]]} {
  error "UYVY top verification failed: mipi_gen_0 has wrong module"
}
set h_total [get_property CONFIG.H_TOTAL $generator]
set h_active [get_property CONFIG.H_ACTIVE $generator]
set v_total [get_property CONFIG.V_TOTAL $generator]
set v_active [get_property CONFIG.V_ACTIVE $generator]
if {$h_total != 2268 || $h_active != 960 || $v_total != 2200 || $v_active != 2166} {
  error "UYVY raster verification failed: H_TOTAL=$h_total H_ACTIVE=$h_active V_TOTAL=$v_total V_ACTIVE=$v_active, expected 2268/960/2200/2166"
}
set fsync_gate [get_property CONFIG.FSYNC_GATE $generator]
set fsync_rise [get_property CONFIG.FSYNC_RISE $generator]
if {$fsync_gate != 1 || $fsync_rise != 1} {
  error "UYVY fsync verification failed: FSYNC_GATE=$fsync_gate FSYNC_RISE=$fsync_rise, expected 1/1"
}
if {[llength [get_bd_pins -quiet mipi_gen_0/fsync_in]] == 0 || [llength [get_bd_ports -quiet fsync_in]] == 0} {
  error "UYVY fsync verification failed: fsync_in is not on mipi_gen_0 and the block-design port"
}
set part [get_property PART [current_project]]
if {$part ne "xczu4ev-sfvc784-2-i"} {
  error "UYVY part verification failed: $part"
}
puts "UYVY_RASTER_VERIFIED part=$part H_TOTAL=$h_total H_ACTIVE=$h_active V_TOTAL=$v_total V_ACTIVE=$v_active"

# Reserved-row changes must not alter the proven PCIe endpoint configuration.
set xdma [get_bd_cells xdma_0]
foreach {property expected} {
  CONFIG.pf0_device_id 9034
  CONFIG.pl_link_cap_max_link_speed 8.0_GT/s
  CONFIG.pl_link_cap_max_link_width X4
  CONFIG.axisten_freq 250
  CONFIG.axilite_master_en true
  CONFIG.axilite_master_size 64
  CONFIG.axilite_master_scale Kilobytes
  CONFIG.xdma_size 64
  CONFIG.xdma_scale Kilobytes
} {
  set actual [get_property $property $xdma]
  if {$actual ne $expected} {
    error "PCIe pre-synthesis verification failed: $property is $actual, expected $expected"
  }
  puts "PCIE_CONFIG_VERIFIED $property=$actual"
}
puts "UYVY_TOP_VERIFIED design_uyvy_wrapper -> design_uyvy -> 3xlane_inject_uyvy + mipi_gen_uyvy"

if {[llength [get_runs -quiet synth_uyvy]] == 0} {
  create_run synth_uyvy \
    -flow {Vivado Synthesis 2020} \
    -strategy {Vivado Synthesis Defaults}
}
if {[llength [get_runs -quiet impl_uyvy]] == 0} {
  create_run impl_uyvy \
    -parent_run synth_uyvy \
    -flow {Vivado Implementation 2020} \
    -strategy {Vivado Implementation Defaults}
}

set synth_srcset [get_property SRCSET [get_runs synth_uyvy]]
set synth_top [get_property TOP [get_filesets $synth_srcset]]
set impl_parent [get_property PARENT [get_runs impl_uyvy]]
puts "UYVY_RUN_TARGET synth=synth_uyvy srcset=$synth_srcset top=$synth_top impl=impl_uyvy parent=$impl_parent"
if {$synth_srcset ne "sources_1" || $synth_top ne "design_uyvy_wrapper" || $impl_parent ne "synth_uyvy"} {
  error "refusing to synthesize: run does not target design_uyvy_wrapper"
}

if {[info exists ::env(UYVY_STOP_BEFORE_IMPL)] && $::env(UYVY_STOP_BEFORE_IMPL) eq "1"} {
  puts "UYVY_STOP_BEFORE_IMPL"
  close_project
  return
}

set gate_script [file join $root rtl_sim_gate run_gate.sh]
puts "UYVY_RTL_GATE $gate_script"
if {[catch {exec /bin/bash $gate_script >@stdout 2>@stderr} gate_error]} {
  error "RTL sim gate failed: $gate_error"
}

reset_run synth_uyvy
set incremental_checkpoint [file join $root project_1.runs impl_uyvy_mipi_diag design_uyvy_wrapper_routed.dcp]
if {![file exists $incremental_checkpoint]} {
  error "hardware-proven UYVY incremental checkpoint is missing: $incremental_checkpoint"
}
set_property INCREMENTAL_CHECKPOINT $incremental_checkpoint [get_runs impl_uyvy]
puts "UYVY_INCREMENTAL_CHECKPOINT $incremental_checkpoint"
# Vivado 2020.2 spawns up to four synthesis helpers per run. Eight concurrent
# OOC runs exceed this 32 GiB host's practical memory limit, so cap the run
# scheduler at two jobs to keep synthesis deterministic and avoid swap/OOM.
launch_runs impl_uyvy -to_step write_bitstream -jobs 2
wait_on_run impl_uyvy

set status [get_property STATUS [get_runs impl_uyvy]]
set progress [get_property PROGRESS [get_runs impl_uyvy]]
puts "UYVY_IMPL_STATUS $status"
puts "UYVY_IMPL_PROGRESS $progress"

if {[string match "*Complete*" $status]} {
  open_run impl_uyvy

  # Do not accept a bitstream unless every PCIe primitive landed at the
  # hardware-proven location from the working RAW12 implementation.
  set pcie_locations [list \
    [list {.*gen_gthe4_channel_inst\[0\]\.GTHE4_CHANNEL_PRIM_INST$} GTHE4_CHANNEL_X0Y4] \
    [list {.*gen_gthe4_channel_inst\[1\]\.GTHE4_CHANNEL_PRIM_INST$} GTHE4_CHANNEL_X0Y5] \
    [list {.*gen_gthe4_channel_inst\[2\]\.GTHE4_CHANNEL_PRIM_INST$} GTHE4_CHANNEL_X0Y6] \
    [list {.*gen_gthe4_channel_inst\[3\]\.GTHE4_CHANNEL_PRIM_INST$} GTHE4_CHANNEL_X0Y7] \
    [list {.*/bufg_gt_sysclk$} BUFG_GT_X0Y30] \
    [list {.*/bufg_gt_coreclk$} BUFG_GT_X0Y36] \
    [list {.*/bufg_gt_intclk$} BUFG_GT_X0Y46] \
    [list {.*/bufg_gt_mcapclk$} BUFG_GT_X0Y45] \
    [list {.*/bufg_gt_pclk$} BUFG_GT_X0Y44] \
    [list {.*gen_cpll_cal_inst\[0\].*bufg_gt_txoutclkmon_inst$} BUFG_GT_X0Y28] \
    [list {.*gen_cpll_cal_inst\[1\].*bufg_gt_txoutclkmon_inst$} BUFG_GT_X0Y39] \
    [list {.*gen_cpll_cal_inst\[2\].*bufg_gt_txoutclkmon_inst$} BUFG_GT_X0Y24] \
    [list {.*gen_cpll_cal_inst\[3\].*bufg_gt_txoutclkmon_inst$} BUFG_GT_X0Y41]]
  foreach spec $pcie_locations {
    lassign $spec pattern expected_loc
    set cells [get_cells -hierarchical -regexp $pattern]
    if {[llength $cells] != 1} {
      error "PCIe implementation verification failed: $pattern matched [llength $cells] cells"
    }
    set actual_loc [get_property LOC $cells]
    if {$actual_loc ne $expected_loc} {
      error "PCIe implementation verification failed: $cells is at $actual_loc, expected $expected_loc"
    }
    puts "PCIE_IMPL_LOC_VERIFIED $cells -> $actual_loc"
  }

  report_timing_summary -file [file join $root uyvy_timing_summary.rpt]
  report_utilization -file [file join $root uyvy_utilization.rpt]
  puts "UYVY_WNS [get_property STATS.WNS [get_runs impl_uyvy]]"
  puts "UYVY_BIT [file join $root project_1.runs impl_uyvy design_uyvy_wrapper.bit]"
}

set_property TOP $original_top $source_set
update_compile_order -fileset sources_1
close_project

if {![string match "*Complete*" $status]} {
  error "UYVY implementation did not complete: $status"
}
