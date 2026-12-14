# Full Tcl. Runs after init_design, when the netlist exists.
# The XDC reader cannot use if, so this hook is what fails the run
# if a first-stage synchronizer pin is missing.
set d10_present [get_cells -quiet -hierarchical -filter {NAME =~ *d10_pcie_time_0*}]
if {[llength $d10_present] == 0} {
  error "d10_pcie_time_0 is missing from the implementation netlist"
}
foreach item {
  {phc_meta_reg 6.667}
  {permit_meta_reg 6.667}
  {host_toggle_meta_reg 6.667}
  {record_meta_reg 4.000}
  {edge_tog_meta_reg 4.000}
} {
  set leaf [lindex $item 0]
  set limit [lindex $item 1]
  set pins [get_pins -quiet -hierarchical -filter [format {NAME =~ *d10_pcie_time_0/inst/%s*/D} $leaf]]
  if {[llength $pins] == 0} {
    error "d10 synchronizer pins not found: $leaf"
  }
  # Vivado 2020.2 rejects -datapath_only when -from is omitted and it
  # cannot infer a launch pin (Constraints 18-540). Take the leaf driver
  # of each synchronizer D pin; that is the register Q on the other clock.
  set src {}
  foreach pin $pins {
    set net [get_nets -quiet -of_objects $pin]
    if {[llength $net] == 0} {
      error "d10 synchronizer $leaf pin $pin has no net"
    }
    set drivers [get_pins -quiet -leaf -of_objects $net -filter {DIRECTION == OUT}]
    if {[llength $drivers] == 0} {
      error "d10 synchronizer $leaf pin $pin has no launch pin"
    }
    foreach driver $drivers {
      lappend src $driver
    }
  }
  set src [lsort -unique $src]
  set_max_delay -datapath_only $limit -from $src -to $pins
  puts "D10_MAX_DELAY $leaf to=[llength $pins] from=[llength $src] $limit"
}
