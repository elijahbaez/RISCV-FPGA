# Vivado Non-Project Batch Synthesis, CDC Check, Implementation & Bitstream
# Phase 4: 100 MHz RV32IM + mac4.s8 + Mode-0 SPI Slave (2-FF CDC) + 640x480@60Hz VGA Telemetry
# Launch from repository root:
#   C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\vivado_synth_phase4.tcl

set out_dir "sim/vivado_phase4"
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
    rtl/mac4_unit.sv
    rtl/csr_unit.sv
    rtl/rv32im_pipe_core.sv
    rtl/clk_gen.sv
    rtl/vram.sv
    rtl/vga_ctrl.sv
    rtl/spi_slave.sv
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
report_cdc -details -file $out_dir/post_route_cdc.rpt
report_drc -file $out_dir/post_route_drc.rpt

write_checkpoint -force $out_dir/post_route.dcp
write_bitstream -force $out_dir/basys3_top.bit

puts "=== Vivado Phase 4 Build Complete: $out_dir/basys3_top.bit ==="
