# Vivado Non-Project Batch Synthesis, Implementation & Bitstream for Phase 2 (100 MHz RV32IM)
# Launch from repository root: vivado -mode batch -source scripts/vivado_synth_phase2.tcl

set out_dir "sim/vivado_phase2"
file mkdir $out_dir

set part "xc7a35tcpg236-1"
set_part $part

read_verilog -sv {
    rtl/rv32_pkg.sv
    rtl/iram.sv
    rtl/dram.sv
    rtl/pc_reg.sv
    rtl/imm_gen.sv
    rtl/regfile.sv
    rtl/alu.sv
    rtl/control_unit.sv
    rtl/hazard_unit.sv
    rtl/mul_unit.sv
    rtl/rv32im_pipe_core.sv
    rtl/seven_seg_mux.sv
    rtl/basys3_top.sv
}

read_xdc constraints/basys3.xdc

synth_design -top basys3_top -part $part
report_utilization -file $out_dir/post_synth_utilization.rpt
report_timing_summary -file $out_dir/post_synth_timing.rpt

opt_design
place_design
phys_opt_design
route_design

report_utilization -file $out_dir/post_route_utilization.rpt
report_timing_summary -file $out_dir/post_route_timing.rpt
report_drc -file $out_dir/post_route_drc.rpt

write_bitstream -force $out_dir/basys3_top.bit

puts "=== Vivado Phase 2 Build Complete: $out_dir/basys3_top.bit ==="
