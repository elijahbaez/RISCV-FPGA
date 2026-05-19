# Custom RISC-V AI Co-Processor (RV32IM + AI-SIMD SoC) — Build & Verification Guide

## Project Overview & Goal
Design, synthesize, and verify a 5-stage pipelined RISC-V processor (`RV32IM` + custom `mac4.s8` INT8 SIMD instruction) in SystemVerilog on an AMD Artix-7 FPGA (**Digilent Basys 3**). The core operates strictly out of deterministic single-cycle on-chip Block RAM (225 KB total) and acts as a hardware neural network accelerator offloaded over SPI from an **ESP32-S3** host microcontroller (shared with my Edge-AI BMC project).

A primary objective of this build is **ASIC/FPGA Design Verification (DV)**: constructing a self-checking UVM / constrained-random SystemVerilog testbench, SystemVerilog Assertions (SVA), a golden reference scoreboard, and functional coverage to validate RTL correctness at scale.

---

## Hardware & Tools I Have Available
* **FPGA Board:** Digilent Basys 3 (AMD Artix-7 XC7A35T, 225 KB BRAM, 16 switches, 16 LEDs, 4-digit 7-segment display, VGA port, Pmod headers)
* **Host Microcontroller (SPI Master):** Freenove ESP32-S3-WROOM CAM (Dual-core 240 MHz Xtensa LX7, 8 MB Flash, 8 MB PSRAM, 3.3V logic)
* **Cables & Wiring:** Micro-USB data cable, USB-C data cable, 400-point breadboards, M-F / M-M / F-F DuPont jumper wires, BENFEI active VGA-to-HDMI adapter
* **Bench & Soldering Gear:** FNIRSI HS-02A 100W soldering iron (6 tips), Hakko 633-01 holder with brass wool, Kester 44 63/37 0.031" rosin-core solder, Amtech NC-559-V2 flux, desoldering wick (plus silicone mat, heat-shrink tubing, and hot air rework station arriving late Dec 2026)
* **Note on Testing Independence:** The Edge-AI BMC project is not built yet. During simulation, a virtual SPI Master BFM will drive the DUT; during physical hardware bring-up, a minimal ESP-IDF/Arduino SPI test sketch on the ESP32-S3 will stream test vectors and read back results.

---

## Sequential Implementation & Verification Phases

### Phase 0: Toolchain & Environment Setup
* Install **AMD Vivado ML Standard Edition** (with Artix-7 support and `xsim` UVM/SVA simulation).
* Install **Verilator**, **GTKWave**, and the **RISC-V GNU Toolchain (`riscv32-unknown-elf-gcc`)** on Linux / WSL2.
* Set up project directory structure (`rtl/`, `tb/uvm/`, `tb/sva/`, `fw/`, `constraints/`).

### Phase 1: Single-Cycle RV32I Baseline & BRAM Infrastructure
* Implement deterministic 1-cycle BRAM modules (`iram.sv` 32 KB initialized via `$readmemh`, `dram.sv` 64 KB dual-port scratchpad) using Vivado Block RAM inference templates.
* Build the base RV32I datapath (`pc_reg.sv`, `imm_gen.sv`, `regfile.sv` with `x0` hardwired to 0, `alu.sv`, `control_unit.sv`).
* Create `basys3_top.sv` and `basys3.xdc` mapping the 100 MHz clock, reset button, 16 LEDs, and 4-digit 7-segment display for initial board bring-up.

### Phase 2: 5-Stage Pipeline, Hazard Unit & RV32M Hardware Multiplier
* Convert the core into a 100 MHz 5-stage pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) with synchronous pipeline registers (`IF/ID`, `ID/EX`, `EX/MEM`, `MEM/WB`).
* Build `hazard_unit.sv` supporting EX-to-EX and MEM-to-EX forwarding, 1-cycle load-use stalls (`NOP` bubble insertion), and branch/jump control-hazard flushes.
* Implement the RV32M hardware multiplier (`mul_unit.sv`) mapped to Artix-7 **DSP48E1** slices, closing timing at 100 MHz.
* Run the 45 official `riscv-arch-test` RV32I/M compliance tests in Verilator with automated signature checking.

### Phase 3: Custom AI-SIMD ISA Extension (`mac4.s8`) & ML Kernel Benchmarking
* Decode RISC-V `CUSTOM-0` opcode (`0x0B`) to implement `mac4.s8 rd, rs1, rs2`: single-cycle 4-way packed signed INT8 multiply-accumulate (`rd = rd + a0*b0 + a1*b1 + a2*b2 + a3*b3`) on DSP48E1 slices.
* Implement 64-bit hardware performance counter CSRs (`mcycle`, `minstret`).
* Write bare-metal C firmware with inline assembly (`#define MAC4_S8(...)`) running an INT8 quantized MLP/1D-CNN inference loop, using Basys 3 slide switch `SW0` to toggle live between Scalar RV32IM and Custom SIMD modes (~3.8x–5.4x cycle speedup).

### Phase 4: Hardware Peripherals (SPI Slave + CDC & VGA Telemetry)
* Build `spi_slave.sv` with **2-Flip-Flop synchronizer chains** (`ASYNCHRONOUS_REG = "TRUE"`) crossing asynchronous ESP32-S3 `SCLK`/`MOSI`/`CS_n` signals into the 100 MHz FPGA domain, plus a `DONE` interrupt output.
* Support SPI commands to load INT8 weights/inputs into Port B of the dual-port BRAM, trigger inference, and read back classification scores and `mcycle` counts.
* Build `vga_ctrl.sv` (640×480 @ 60 Hz via MMCM 25.175 MHz pixel clock + 76.8 KB BRAM framebuffer) to display live scalar vs. SIMD cycle bars and IPC metrics.
* Verify physical Pmod `JA` ↔ ESP32-S3 SPI transactions on hardware using **Vivado ILA**.

### Phase 5: Design Verification (DV) Upgrade — UVM, Constrained-Random & SVA
* **SystemVerilog Assertions (`rv32_assertions.sv` via `bind`):**
  * `regfile[0] == 32'd0` invariant.
  * Load-use stall protocol check (`pc_en` deasserts and `id_ex_nop` asserts for 1 cycle).
  * CDC edge-detector single-cycle pulse invariant and `CS_n` framing checks.
  * X-propagation checks (`!$isunknown(pc)`, `!$isunknown(mem_addr)`).
* **Constrained-Random UVM Stimulus:** Generate randomized RV32IM + `mac4.s8` instruction sequences weighted (`dist`) toward back-to-back RAW forwarding hazards, load-use dependencies, branch loops, and `0x7F`/`0x80` INT8 saturation boundaries, paired with a virtual SPI Master BFM.
* **Golden Reference Model & Scoreboard:** Cycle-by-cycle C++ (DPI-C) or SystemVerilog OOP reference model checking retired writeback/memory transactions (`wb_valid`, `wb_rd`, `wb_data`, `mem_addr`, `mem_wdata`) automatically in `uvm_scoreboard`.
* **Functional Coverage (`covergroup`):** Track opcode/funct coverage and cross-coverage (`cross`) across instruction types, forwarding paths, stalls, and SPI FSM states across 10,000+ randomized regression seeds.

---

## Target Resume Bullets (XYZ Format)
* **Architected a self-checking UVM verification environment** that achieved **98%+ functional and branch coverage across 10,000+ constrained-random instruction sequences**, by implementing OOP-based sequence items, randomized hazard/SIMD stress scenarios, and a cycle-accurate C/Python golden reference scoreboard.
* **Eliminated pipeline forwarding, stall, and clock-domain crossing (CDC) protocol violations** across **100% of corner-case back-to-back data/control hazards and asynchronous SPI transactions**, by authoring concurrent SystemVerilog Assertions (SVA) and formal/simulation property checks integrated into regression runs.
* **Accelerated quantized INT8 inference 3.8x over a scalar RV32IM baseline** while maintaining **deterministic 1-cycle BRAM access at 100 MHz on an Artix-7 FPGA**, by designing a 5-stage SystemVerilog pipeline with custom SIMD MAC execution, 96 KB dual-port storage, and a 2-FF CDC-synchronized SPI slave.
* **Validated end-to-end ISA compliance and hardware-software co-execution** across **45 official RISC-V compliance suites and bare-metal C workloads with zero post-synthesis regressions**, by automating Verilator/Vivado regressions and verifying physical timing via Vivado ILA on-chip logic analysis.

---

## Prompt Instructions for Next Instance
When I paste this README, act as a senior ASIC/FPGA Design Verification and RTL Engineer. Guide me **one phase (and one module) at a time**, starting with **Phase 0**. For each step, provide exact terminal commands, clean synthesizable SystemVerilog (or UVM/SVA) code, and concrete verification checks I must pass before moving to the next step.
```[cite: 1, 3, 12, 13, 14, 15, 16]