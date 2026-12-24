# Loads sha_top.sdc with stub commands and checks it against the ports of the top module: every port
# pattern matches, every port except the clocks has a constraint, every clock name exists.
# It checks names and coverage only; it is not a timing run.
# usage: tclsh check_sdc.tcl          exit 0 = pass
set here [file dirname [file normalize [info script]]]
set f [open $here/../rtl/m_vlsit_sha_top.sv]; set rtl [read $f]; close $f
set ports {}
foreach {all p} [regexp -all -inline -line {^\s*(?:input|output)\s+(?:wire|logic)\s.*?([io]_[a-z0-9_]+)\s*,?\s*$} $rtl] { lappend ports $p }
set bad 0; set clocks {}
proc fail {msg} { global bad; incr bad; puts "FAIL: $msg" }
proc get_ports {pats} {
  global ports; set r {}
  foreach pat $pats {
    set hit 0
    foreach p $ports { if {[string match [string trimright $pat] $p]} { lappend r $p; set hit 1 } }
    if {!$hit} { fail "no port matches $pat" }
  }
  return $r
}
proc get_clocks {names} { global clocks; foreach n $names { if {[lsearch $clocks $n] < 0} { fail "clock $n not defined" } }; return $names }
proc create_clock {args} { global clocks; lappend clocks [lindex $args 1]; mark [lindex $args end] }
proc mark {pl} { global seen; foreach p $pl { incr seen($p) } }
proc set_input_delay {args} { get_clocks [lindex $args 3]; foreach p [lindex $args end] { if {[string index $p 0] ne "i"} { fail "input delay on $p" } }; mark [lindex $args end] }
proc set_output_delay {args} { get_clocks [lindex $args 3]; foreach p [lindex $args end] { if {[string index $p 0] ne "o"} { fail "output delay on $p" } }; mark [lindex $args end] }
proc set_max_delay {args} { global nmax; incr nmax }
proc set_false_path {args} { if {[lindex $args 0] eq "-from"} { mark [lindex $args 1] } }
foreach async {0 1} {
  catch {unset seen}; set clocks {}; set nmax 0
  set SHA_CORE_PERIOD 2.0; set SHA_APB_PERIOD [expr {$async ? 10.0 : 2.0}]; set SHA_CSR_ASYNC $async; set SHA_IO_FRACTION 0.6
  source $here/sha_top.sdc
  foreach p $ports { if {![info exists seen($p)]} { fail "port $p has no constraint" } }
  if {$nmax != 2 * $async} { fail "SHA_CSR_ASYNC=$async: $nmax max-delay bounds" }
  puts "SHA_CSR_ASYNC=$async: [llength $ports] ports, clocks $clocks, $nmax max-delay bounds"
}
puts [expr {$bad ? "RESULT: FAIL ($bad)" : "RESULT: PASS (names and coverage; not a timing run)"}]
exit [expr {$bad != 0}]
