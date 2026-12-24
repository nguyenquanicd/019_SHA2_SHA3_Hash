# -----------------------------------------------------------------------------------------------
# File        : sha_top.sdc
# Design      : m_vlsit_sha_top (019_SHA2_SHA3_Hash)
# Status      : Block constraints of section 17.1 of the specification. The integrator sets these
#               Tcl variables before sourcing this file:
#                 SHA_CORE_PERIOD  period of i_clk_core in ns
#                 SHA_APB_PERIOD   period of i_clk_apb in ns
#                 SHA_CSR_ASYNC    value of PARA_CSR_ASYNC of the instance: 0 or 1
#                 SHA_IO_FRACTION  part of the period used outside the IP (ASM-011)
#               A variable left unset gets a default and prints a warning. The defaults are planning
#               values; sign-off needs all four set.
# Method      : with SHA_CSR_ASYNC = 1 the two clocks are asynchronous. No asynchronous clock group
#               is used and none shall be added: it would also remove the bound on the write address,
#               write data and read data that cross next to the request and acknowledge bits (EXC-001).
# -----------------------------------------------------------------------------------------------

foreach {sha_var sha_def} {SHA_CORE_PERIOD 2.0 SHA_APB_PERIOD 10.0 SHA_CSR_ASYNC 0 SHA_IO_FRACTION 0.6} {
  if {![info exists $sha_var]} {
    puts "WARNING: sha_top.sdc: $sha_var not set, using the default $sha_def"
    set $sha_var $sha_def
  }
}
if {$SHA_CSR_ASYNC == 0 && $SHA_APB_PERIOD != $SHA_CORE_PERIOD} {
  puts "WARNING: sha_top.sdc: SHA_CSR_ASYNC = 0 needs one clock on both ports, using SHA_CORE_PERIOD for both"
  set SHA_APB_PERIOD $SHA_CORE_PERIOD
}

# ---- Clocks (17.1.1). With SHA_CSR_ASYNC = 0 both ports carry the same clock (7.1): the two clock
# objects have the same period and edges, and the paths between them are timed as one domain.
create_clock -name CLK_CORE -period $SHA_CORE_PERIOD [get_ports i_clk_core]
create_clock -name CLK_APB  -period $SHA_APB_PERIOD  [get_ports i_clk_apb]

# ---- EXC-001: crossing of the register block. Each data path is limited to one period of the
# receiving clock. The receiving side samples the bundle two synchronizer stages after the request
# (or acknowledge) flop has changed, so this bound keeps the bundle stable at the sampling edge.
# The clocks have no phase relation, so the hold check has no meaning and is removed.
if {$SHA_CSR_ASYNC == 1} {
  set_max_delay $SHA_CORE_PERIOD -ignore_clock_latency -from [get_clocks CLK_APB]  -to [get_clocks CLK_CORE]
  set_max_delay $SHA_APB_PERIOD  -ignore_clock_latency -from [get_clocks CLK_CORE] -to [get_clocks CLK_APB]
  set_false_path -hold -from [get_clocks CLK_APB]  -to [get_clocks CLK_CORE]
  set_false_path -hold -from [get_clocks CLK_CORE] -to [get_clocks CLK_APB]
}

# ---- EXC-002: static ports, constant after reset (6.2)
set_false_path -from [get_ports {i_protect_en i_slverr_en}]

# ---- EXC-003: asynchronous assertion of the reset ports. The release is synchronized inside the IP
# by m_vlsit_rst_sync; its output is timed as recovery and removal in its own clock domain.
set_false_path -from [get_ports {i_rst_n_core i_rst_n_apb}]

# ---- Interface budgets (17.1.2)
set sha_core_io [expr {$SHA_CORE_PERIOD * $SHA_IO_FRACTION}]
set sha_apb_io  [expr {$SHA_APB_PERIOD  * $SHA_IO_FRACTION}]
set sha_core_in  [get_ports {i_axi_* i_dma_in_ack i_dma_out_ack i_ent_valid i_ent_data*}]
set sha_core_out [get_ports {o_axi_* o_dma_in_req o_dma_out_req o_ent_req o_irq o_alarm}]
set sha_apb_in   [get_ports {i_apb_*}]
set sha_apb_out  [get_ports {o_apb_*}]
set_input_delay  -max $sha_core_io -clock CLK_CORE $sha_core_in
set_input_delay  -min 0.0          -clock CLK_CORE $sha_core_in
set_output_delay -max $sha_core_io -clock CLK_CORE $sha_core_out
set_output_delay -min 0.0          -clock CLK_CORE $sha_core_out
set_input_delay  -max $sha_apb_io  -clock CLK_APB  $sha_apb_in
set_input_delay  -min 0.0          -clock CLK_APB  $sha_apb_in
set_output_delay -max $sha_apb_io  -clock CLK_APB  $sha_apb_out
set_output_delay -min 0.0          -clock CLK_APB  $sha_apb_out
# Driving cells, loads, transition limits, uncertainty and latency come from the library flow.
