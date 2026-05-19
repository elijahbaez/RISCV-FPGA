# Reusable Vivado GUI Project Generator for RISCV-FPGA (Basys 3 xc7a35tcpg236-1)
# Usage (from Windows PowerShell or Command Prompt):
#   C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\create_vivado_proj.tcl
# Then open the generated project in Vivado GUI:
#   C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat sim\vivado_proj\riscv_fpga.xpr

set script_dir [file normalize [file dirname [info script]]]
set repo_dir   [file normalize "$script_dir/.."]
set proj_name  "riscv_fpga"
set proj_dir   "$repo_dir/sim/vivado_proj"
set part       "xc7a35tcpg236-1"

puts "=== Creating Vivado GUI Project at: $proj_dir ==="
# Clean up any prior Windows directory junctions before create_project -force removes the tree
foreach junc [list \
    "$proj_dir/$proj_name.sim/sim_1/behav/xsim/fw" \
    "$proj_dir/$proj_name.sim/sim_1/behav/xsim/sim/unit" \
] {
    if {[file exists $junc]} {
        catch {exec cmd /c rmdir "[file nativename $junc]"}
    }
}
create_project -force $proj_name $proj_dir -part $part

# 1. Design Sources (referenced in-place, not copied, so WSL2/editor changes sync live)
set rtl_files [lsort [glob -nocomplain "$repo_dir/rtl/*.sv"]]
if {[llength $rtl_files] == 0} {
    error "No RTL .sv files found under $repo_dir/rtl"
}
add_files -fileset sources_1 -norecurse $rtl_files

# Add compiled firmware .hex images if present (run `make fw fw-phase3` in WSL2 to update)
set fw_hex_files [lsort [glob -nocomplain "$repo_dir/fw/*.hex"]]
if {[llength $fw_hex_files] > 0} {
    add_files -fileset sources_1 -norecurse $fw_hex_files
}

# Set top module and absolute default firmware path for Project-Mode Synthesis
set_property top basys3_top [get_filesets sources_1]
set_property generic "IRAM_INIT_FILE=\"$repo_dir/fw/phase4_soc_fw.hex\"" [get_filesets sources_1]

# 2. Constraints
set xdc_file "$repo_dir/constraints/basys3.xdc"
if {[file exists $xdc_file]} {
    add_files -fileset constrs_1 -norecurse $xdc_file
}

# 3. Simulation Sources (SystemVerilog unit TBs, arch TB, and any UVM/SVA files)
set sim_files {}
foreach dir_glob [list \
    "$repo_dir/tb/unit/*.sv" \
    "$repo_dir/tb/arch_test/*.sv" \
    "$repo_dir/tb/sva/*.sv" \
    "$repo_dir/tb/uvm/*.sv" \
] {
    foreach f [lsort [glob -nocomplain $dir_glob]] {
        lappend sim_files $f
    }
}

# Include Phase 0 UVM + SVA smoke test if present
set smoke_uvm "$repo_dir/sim/phase0_vivado/smoke_uvm.sv"
if {[file exists $smoke_uvm]} {
    lappend sim_files $smoke_uvm
}

if {[llength $sim_files] > 0} {
    add_files -fileset sim_1 -norecurse $sim_files
}

# Default simulation top: Phase 4 SPI+VGA SoC testbench (change in GUI to run any TB)
if {[file exists "$repo_dir/tb/uvm/rv32_uvm_tb_top.sv"]} {
    set_property top rv32_uvm_tb_top [get_filesets sim_1]
} elseif {[file exists "$repo_dir/tb/unit/phase4_soc_tb.sv"]} {
    set_property top phase4_soc_tb [get_filesets sim_1]
} elseif {[file exists "$repo_dir/tb/unit/phase3_bench_tb.sv"]} {
    set_property top phase3_bench_tb [get_filesets sim_1]
} else {
    set_property top basys3_top_tb [get_filesets sim_1]
}
set_property top_lib xil_defaultlib [get_filesets sim_1]
set_property include_dirs "$repo_dir/tb/uvm" [get_filesets sim_1]

# 4. Enable UVM 1.2 + SVA in Vivado xsim and run simulations to $finish
set sim_fs [get_filesets sim_1]
set_property -name {xsim.compile.xvlog.more_options}   -value {-L uvm} -objects $sim_fs
set_property -name {xsim.elaborate.xelab.more_options} -value {-L uvm} -objects $sim_fs
set_property -name {xsim.simulate.runtime}             -value {all}    -objects $sim_fs

# Note: In Project-Mode xsim, relative paths like "fw/phase3_ai_bench.hex" resolve relative to
# <proj>.sim/sim_1/behav/xsim. Pre-populate junctions/copies so $readmemh finds fw/ and sim/unit/.
set xsim_run_dir "$proj_dir/$proj_name.sim/sim_1/behav/xsim"
file mkdir $xsim_run_dir

proc link_or_copy_dir {src dst} {
    if {![file exists $src]} { return }
    if {[file exists $dst]} { return }
    set native_src [file nativename $src]
    set native_dst [file nativename $dst]
    if {[catch {exec cmd /c mklink /J "$native_dst" "$native_src"} err]} {
        file copy -force $src $dst
    }
}

link_or_copy_dir "$repo_dir/fw" "$xsim_run_dir/fw"
if {[file exists "$repo_dir/sim/unit"]} {
    file mkdir "$xsim_run_dir/sim"
    link_or_copy_dir "$repo_dir/sim/unit" "$xsim_run_dir/sim/unit"
}

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "=== Project Created Successfully ==="
puts "Open in Vivado GUI: $proj_dir/$proj_name.xpr"
puts "Tip: In Simulation Sources, right-click any *_tb or smoke_uvm -> 'Set as Top' -> Run Simulation."
close_project
