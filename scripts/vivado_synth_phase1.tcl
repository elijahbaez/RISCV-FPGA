# Vivado Non-Project Batch Synthesis, Implementation & Bitstream for Phase 1 (Basys 3)
# Launch from repository root: vivado -mode batch -source scripts/vivado_synth_phase1.tcl

set out_dir "sim/vivado_phase1"
file mkdir $out_dir

set part "xc7a35tcpg236-1"
set_part $part

# Read SystemVerilog RTL
read_verilog -sv {
    rtl/rv32_pkg.sv
    rtl/iram.sv
    rtl/dram.sv
    rtl/pc_reg.sv
    rtl/imm_gen.sv
    rtl/regfile.sv
    rtl/alu.sv
    rtl/control_unit.sv
    rtl/rv32i_core.sv
    rtl/seven_seg_mux.sv
    rtl/basys3_top.sv
}

# Read Basys 3 XDC constraints
read_xdc constraints/basys3.xdc

# Synthesize
synth_design -top basys3_top -part $part
report_utilization -file $out_dir/post_synth_utilization.rpt
report_timing_summary -file $out_dir/post_synth_timing.rpt

# Optimize, Place, Route
opt_design
place_design
phys_opt_design
route_design

report_utilization -file $out_dir/post_route_utilization.rpt
report_timing_summary -file $out_dir/post_route_timing.rpt
report_drc -file $out_dir/post_route_drc.rpt

# Generate bitstream for Basys 3 bring-up
write_bitstream -force $out_dir/basys3_top.bit

puts "=== Vivado Phase 1 Build Complete: $out_dir/basys3_top.bit ==="
