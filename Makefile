# Custom RISC-V AI Co-Processor (RV32IM + AI-SIMD SoC)
# Run from WSL2 inside /mnt/c/Users/Admin/RISCV-FPGA

SHELL := /bin/bash

SIM_DIR := sim
RTL_DIR := rtl
TB_DIR  := tb
FW_DIR  := fw

VERILATOR ?= verilator
VERILATOR_FLAGS := --binary --timing -Wall -Wno-DECLFILENAME --assert

# Auto-detect RISC-V GNU toolchain (supports native rv32 or multilib rv64)
RISCV_PREFIX ?= $(shell command -v riscv32-unknown-elf-gcc >/dev/null 2>&1 && echo riscv32-unknown-elf- || echo riscv64-unknown-elf-)
RISCV_GCC     := $(RISCV_PREFIX)gcc
RISCV_OBJDUMP := $(RISCV_PREFIX)objdump
RISCV_OBJCOPY := $(RISCV_PREFIX)objcopy
RISCV_RV32I_FLAGS  := -march=rv32i  -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles
RISCV_RV32IM_FLAGS := -march=rv32im_zicsr -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles

PHASE1_CORE_RTL := \
	$(RTL_DIR)/rv32_pkg.sv \
	$(RTL_DIR)/iram.sv \
	$(RTL_DIR)/dram.sv \
	$(RTL_DIR)/pc_reg.sv \
	$(RTL_DIR)/imm_gen.sv \
	$(RTL_DIR)/regfile.sv \
	$(RTL_DIR)/alu.sv \
	$(RTL_DIR)/control_unit.sv \
	$(RTL_DIR)/rv32i_core.sv

PHASE2_CORE_RTL := \
	$(RTL_DIR)/rv32_pkg.sv \
	$(RTL_DIR)/iram.sv \
	$(RTL_DIR)/dram.sv \
	$(RTL_DIR)/pc_reg.sv \
	$(RTL_DIR)/imm_gen.sv \
	$(RTL_DIR)/regfile.sv \
	$(RTL_DIR)/alu.sv \
	$(RTL_DIR)/control_unit.sv \
	$(RTL_DIR)/hazard_unit.sv \
	$(RTL_DIR)/mul_unit.sv \
	$(RTL_DIR)/mac4_unit.sv \
	$(RTL_DIR)/csr_unit.sv \
	$(RTL_DIR)/rv32im_pipe_core.sv

SOC_RTL := \
	$(PHASE2_CORE_RTL) \
	$(RTL_DIR)/clk_gen.sv \
	$(RTL_DIR)/vram.sv \
	$(RTL_DIR)/vga_ctrl.sv \
	$(RTL_DIR)/spi_slave.sv \
	$(RTL_DIR)/seven_seg_mux.sv \
	$(RTL_DIR)/basys3_top.sv

.PHONY: help phase0-check fw fw-phase3 fw-phase4 lint sim-phase1 sim-phase2 sim-phase3 sim-phase4 arch-test clean

help:
	@echo "Available targets:"
	@echo "  make phase0-check   Verify Verilator, GTKWave, RV32IM GCC, and Vivado availability"
	@echo "  make fw             Build Phase 1 bare-metal bring-up firmware (fw/phase1_bringup.hex)"
	@echo "  make fw-phase3      Build Phase 3 INT8 ML benchmark firmware (fw/phase3_ai_bench.hex)"
	@echo "  make fw-phase4      Build Phase 4 SPI + VGA telemetry firmware (fw/phase4_soc_fw.hex)"
	@echo "  make lint           Run Verilator lint-only -Wall on Basys 3 SoC RTL"
	@echo "  make sim-phase1     Run Phase 1 unit & RV32I core Verilator tests"
	@echo "  make sim-phase2     Run Phase 2 hazard/RV32M unit, pipeline, and 100 MHz SoC tests"
	@echo "  make sim-phase3     Run Phase 3 mac4.s8/CSR tests and ML Scalar vs SIMD benchmark"
	@echo "  make sim-phase4     Run Phase 4 SPI CDC, VGA timing, and end-to-end SoC offload tests"
	@echo "  make arch-test      Run official riscv-arch-test RV32I/M suite with signature diff"
	@echo "  make clean          Remove generated simulation and build artifacts in $(SIM_DIR)/"

phase0-check:
	@chmod +x scripts/phase0_check.sh
	@RISCV_PREFIX="$(RISCV_PREFIX)" ./scripts/phase0_check.sh

fw: $(FW_DIR)/phase1_bringup.hex

$(FW_DIR)/phase1_bringup.hex: $(FW_DIR)/crt0.S $(FW_DIR)/phase1_bringup.c $(FW_DIR)/link.ld
	@mkdir -p $(SIM_DIR)
	$(RISCV_GCC) $(RISCV_RV32I_FLAGS) -T $(FW_DIR)/link.ld -o $(SIM_DIR)/phase1_bringup.elf $(FW_DIR)/crt0.S $(FW_DIR)/phase1_bringup.c
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/phase1_bringup.elf $(SIM_DIR)/phase1_bringup.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/phase1_bringup.bin $(FW_DIR)/phase1_bringup.hex

fw-phase3: $(FW_DIR)/phase3_ai_bench.hex

$(FW_DIR)/phase3_ai_bench.hex: $(FW_DIR)/crt0.S $(FW_DIR)/phase3_ai_bench.c $(FW_DIR)/link.ld
	@mkdir -p $(SIM_DIR)
	$(RISCV_GCC) $(RISCV_RV32IM_FLAGS) -T $(FW_DIR)/link.ld -o $(SIM_DIR)/phase3_ai_bench.elf $(FW_DIR)/crt0.S $(FW_DIR)/phase3_ai_bench.c
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/phase3_ai_bench.elf $(SIM_DIR)/phase3_ai_bench.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/phase3_ai_bench.bin $(FW_DIR)/phase3_ai_bench.hex

fw-phase4: $(FW_DIR)/phase4_soc_fw.hex

$(FW_DIR)/phase4_soc_fw.hex: $(FW_DIR)/crt0.S $(FW_DIR)/phase4_soc_fw.c $(FW_DIR)/link.ld
	@mkdir -p $(SIM_DIR)
	$(RISCV_GCC) $(RISCV_RV32IM_FLAGS) -T $(FW_DIR)/link.ld -o $(SIM_DIR)/phase4_soc_fw.elf $(FW_DIR)/crt0.S $(FW_DIR)/phase4_soc_fw.c
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/phase4_soc_fw.elf $(SIM_DIR)/phase4_soc_fw.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/phase4_soc_fw.bin $(FW_DIR)/phase4_soc_fw.hex

lint:
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME --top-module basys3_top $(SOC_RTL)

sim-phase1: fw lint
	@mkdir -p $(SIM_DIR)/unit
	@printf '12345678\n00000013\n00000013\nDEADBEEF\n' > $(SIM_DIR)/unit/bram_init.hex
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_bram -o Vbram_tb $(RTL_DIR)/iram.sv $(RTL_DIR)/dram.sv $(TB_DIR)/unit/bram_tb.sv
	./$(SIM_DIR)/unit/obj_bram/Vbram_tb
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_datapath -o Vdatapath_tb $(RTL_DIR)/rv32_pkg.sv $(RTL_DIR)/pc_reg.sv $(RTL_DIR)/imm_gen.sv $(RTL_DIR)/regfile.sv $(RTL_DIR)/alu.sv $(RTL_DIR)/control_unit.sv $(TB_DIR)/unit/datapath_tb.sv
	./$(SIM_DIR)/unit/obj_datapath/Vdatapath_tb
	$(RISCV_GCC) -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x00000000 -o $(SIM_DIR)/unit/rv32i_isa_test.elf $(TB_DIR)/unit/rv32i_isa_test.S
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/unit/rv32i_isa_test.elf $(SIM_DIR)/unit/rv32i_isa_test.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/unit/rv32i_isa_test.bin $(SIM_DIR)/unit/rv32i_isa_test.hex
	$(VERILATOR) $(VERILATOR_FLAGS) --trace -Mdir $(SIM_DIR)/unit/obj_core -o Vrv32i_core_tb $(PHASE1_CORE_RTL) $(TB_DIR)/unit/rv32i_core_tb.sv
	./$(SIM_DIR)/unit/obj_core/Vrv32i_core_tb

sim-phase2: fw lint
	@mkdir -p $(SIM_DIR)/unit
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_mul_haz -o Vmul_hazard_tb $(RTL_DIR)/rv32_pkg.sv $(RTL_DIR)/hazard_unit.sv $(RTL_DIR)/mul_unit.sv $(TB_DIR)/unit/mul_hazard_tb.sv
	./$(SIM_DIR)/unit/obj_mul_haz/Vmul_hazard_tb
	$(RISCV_GCC) -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x00000000 -o $(SIM_DIR)/unit/rv32im_hazard_test.elf $(TB_DIR)/unit/rv32im_hazard_test.S
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/unit/rv32im_hazard_test.elf $(SIM_DIR)/unit/rv32im_hazard_test.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/unit/rv32im_hazard_test.bin $(SIM_DIR)/unit/rv32im_hazard_test.hex
	$(VERILATOR) $(VERILATOR_FLAGS) --trace -Mdir $(SIM_DIR)/unit/obj_pipe -o Vrv32im_pipe_tb $(PHASE2_CORE_RTL) $(TB_DIR)/unit/rv32im_pipe_tb.sv
	./$(SIM_DIR)/unit/obj_pipe/Vrv32im_pipe_tb
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_soc -o Vbasys3_top_tb $(SOC_RTL) $(TB_DIR)/unit/basys3_top_tb.sv
	./$(SIM_DIR)/unit/obj_soc/Vbasys3_top_tb

sim-phase3: fw-phase3 lint
	@mkdir -p $(SIM_DIR)/unit
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_mac4_csr -o Vmac4_csr_unit_tb $(RTL_DIR)/mac4_unit.sv $(RTL_DIR)/csr_unit.sv $(TB_DIR)/unit/mac4_csr_unit_tb.sv
	./$(SIM_DIR)/unit/obj_mac4_csr/Vmac4_csr_unit_tb
	$(RISCV_GCC) -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x00000000 -o $(SIM_DIR)/unit/mac4_csr_pipe_test.elf $(TB_DIR)/unit/mac4_csr_pipe_test.S
	$(RISCV_OBJCOPY) -O binary $(SIM_DIR)/unit/mac4_csr_pipe_test.elf $(SIM_DIR)/unit/mac4_csr_pipe_test.bin
	python3 scripts/bin2hex.py $(SIM_DIR)/unit/mac4_csr_pipe_test.bin $(SIM_DIR)/unit/mac4_csr_pipe_test.hex
	$(VERILATOR) $(VERILATOR_FLAGS) --trace -Mdir $(SIM_DIR)/unit/obj_pipe -o Vrv32im_pipe_tb $(PHASE2_CORE_RTL) $(TB_DIR)/unit/rv32im_pipe_tb.sv
	./$(SIM_DIR)/unit/obj_pipe/Vrv32im_pipe_tb +HEX=$(SIM_DIR)/unit/mac4_csr_pipe_test.hex +MAGIC=600DA151
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_p3_bench -o Vphase3_bench_tb $(SOC_RTL) $(TB_DIR)/unit/phase3_bench_tb.sv
	./$(SIM_DIR)/unit/obj_p3_bench/Vphase3_bench_tb

sim-phase4: fw-phase4 lint
	@mkdir -p $(SIM_DIR)/unit
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_spi_vga -o Vspi_vga_unit_tb $(RTL_DIR)/dram.sv $(RTL_DIR)/spi_slave.sv $(RTL_DIR)/vram.sv $(RTL_DIR)/vga_ctrl.sv $(TB_DIR)/unit/spi_vga_unit_tb.sv
	./$(SIM_DIR)/unit/obj_spi_vga/Vspi_vga_unit_tb
	$(VERILATOR) $(VERILATOR_FLAGS) -Mdir $(SIM_DIR)/unit/obj_p4_soc -o Vphase4_soc_tb $(SOC_RTL) $(TB_DIR)/unit/phase4_soc_tb.sv
	./$(SIM_DIR)/unit/obj_p4_soc/Vphase4_soc_tb

arch-test:
	@chmod +x scripts/run_arch_tests.sh
	@RISCV_PREFIX="$(RISCV_PREFIX)" ./scripts/run_arch_tests.sh

clean:
	rm -rf $(SIM_DIR)/*
