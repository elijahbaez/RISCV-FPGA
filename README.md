# Custom RISC-V AI Co-Processor (`RV32IM` + `mac4.s8` AI-SIMD SoC)

A **100 MHz 5-stage pipelined RISC-V (`RV32IM` + custom `CUSTOM-0` `mac4.s8` INT8 SIMD ISA extension)** System-on-Chip synthesized for the **Digilent Basys 3 (AMD Artix-7 `xc7a35tcpg236-1`)**, featuring deterministic dual-port Block RAM, a **2-FF CDC Mode-0 SPI Slave** bridge for host offload, a **`640×480 @ 60 Hz` VGA live telemetry dashboard**, **47/47 official `riscv-arch-test`** compliance, and a **self-checking UVM 1.2 + SVA** verification environment.

---

## Highlights & Verified Metrics

| Category | Verified Result |
|---|---|
| **ISA & AI Acceleration** | `RV32IM` + `Zicsr` (`mcycle`/`minstret`) + custom `mac4.s8` (`0x0B`) 4-way signed INT8 MAC on `DSP48E1` slices |
| **INT8 MLP Speedup** | **`6.34x`** (`12,233` Scalar RV32IM cycles → `1,930` `mac4.s8` SIMD cycles, bit-exact parity) |
| **RISC-V Compliance** | **`47 / 47` PASSED** (`39` RV32I + `8` RV32M suites matched against `qemu-system-riscv32`) |
| **UVM + SVA DV (3 Seeds)** | **`34,826`** retired random instructions (`11,525–11,652`/seed), **`144`** SPI bursts, **`0` mismatches**, **`99.13%`** avg (`98.27%` CPU / `100.00%` SPI) coverage |
| **Vivado 2026.2 Timing** | `100.000 MHz` Core (`WNS = +0.390 ns`), `25.175 MHz` VGA (`WNS = +30.917 ns`), `0` failing endpoints |
| **CDC & DRC Signoff** | **`0` CDC warnings** (`21/21` `ASYNC_REG` synchronized paths), **`0` DRC errors** |
| **Artix-7 Utilization** | `3,139` LUTs (`15.09%`), `2,082` FFs (`5.00%`), `44 / 50` `RAMB36E1` (`88.00%`), `8 / 90` `DSP48E1` (`8.89%`) |

---

## Hardware & Verification Gallery

> Save screenshots and board photos into [`docs/images/`](docs/images/README.md) with the filenames below to populate this showcase automatically.

### Basys 3 Board & Live 640×480 VGA Telemetry
![Basys 3 Running INT8 AI Telemetry on VGA](docs/images/basys3_hardware_vga.jpg)
*Basys 3 running `fw/phase4_soc_fw.hex`: slide switch `SW0` toggles Scalar RV32IM vs. `mac4.s8` SIMD mode while `SW1` switches the 7-segment display between active cycle count and `6.34x` speedup.*

### Vivado Implementation, Timing & Resource Utilization
![Vivado Post-Route Timing and Device View](docs/images/vivado_implementation_timing.png)
*Post-route 100 MHz system clock (`WNS = +0.390 ns`) and 25.175 MHz VGA pixel clock (`WNS = +30.917 ns`) timing closure on `xc7a35tcpg236-1`.*

### Phase 5 UVM + SVA Regression & Waveforms
![Vivado xsim UVM and SVA Regression](docs/images/uvm_xsim_regression.png)
*Vivado `xsim` constrained-random UVM 1.2 scoreboard + `bind` SVA assertions achieving `98.27%` CPU / `100.00%` SPI coverage across 34,826 retired instructions (3 seeds).*

### Verilator + Surfer Pipeline Hazard Waveforms
![Verilator Surfer Pipeline Trace](docs/images/verilator_surfer.png)
*Cycle-accurate Verilator trace in Surfer inspecting 5-stage forwarding (`FWD_EX_MEM`, `FWD_MEM_WB`), 1-cycle load-use stalls, and `mac4.s8` execution.*

---

## SoC Architecture

```mermaid
flowchart LR
    HOST["External SPI Master<br/>(ESP32-S3 / UVM BFM)<br/>Pmod JA: CS_n, SCLK, MOSI, MISO, DONE"] -->|"2-FF ASYNC_REG CDC"| SPI["spi_slave<br/>(Mode 0 FSM)"]
    CLK["clk_gen<br/>(MMCME2_BASE 900 MHz VCO)"] -->|"100.000 MHz"| CORE["rv32im_pipe_core<br/>IF -> ID -> EX -> MEM -> WB<br/>3-Port RF + Hazard + CSR"]
    CLK -->|"25.175 MHz"| VGA["vga_ctrl<br/>640x480 @ 60 Hz<br/>RGB444 + Hsync/Vsync"]
    CORE <-->|"Port A (Fetch) + Port B (.rodata)"| IRAM["iram (32 KB)<br/>8x RAMB36E1"]
    CORE <-->|"Port A (RW)"| DRAM["dram (64 KB)<br/>16x RAMB36E1"]
    SPI <-->|"Port B (Byte-WE DMA)"| DRAM
    CORE <-->|"Port A (100 MHz RW)"| VRAM["vram (76.8 KB, 640x480@2bpp)<br/>20x RAMB36E1"]
    VRAM -->|"Port B (25.175 MHz RO)"| VGA
    CORE <-->|"0x2000_xxxx"| MMIO["MMIO + 7-Seg + LEDs + SW"]
```

### Key RTL Modules (`rtl/`)
- **Pipeline Core ([`rv32im_pipe_core.sv`](rtl/rv32im_pipe_core.sv), [`rv32_pkg.sv`](rtl/rv32_pkg.sv)):** 5-stage (`IF → ID → EX → MEM → WB`) RV32IM processor with 3-port register file ([`regfile.sv`](rtl/regfile.sv)), EX-to-EX / MEM-to-EX / accumulator forwarding + load-use bubble insertion ([`hazard_unit.sv`](rtl/hazard_unit.sv)), and 64-bit CSRs `mcycle`/`minstret` ([`csr_unit.sv`](rtl/csr_unit.sv)).
- **Custom AI-SIMD Unit ([`mac4_unit.sv`](rtl/mac4_unit.sv)):** Executes `mac4.s8 rd, rs1, rs2` (`CUSTOM-0` `0x0B`): $rd \leftarrow rd + \sum_{k=0}^{3} a_k \cdot b_k$ using Artix-7 `DSP48E1` slices with a 1-cycle `MREG` pipeline stage to close 100 MHz timing.
- **RV32M Multiplier/Divider ([`mul_unit.sv`](rtl/mul_unit.sv)):** Pipelined `DSP48E1` multiplier (`MUL`/`MULH`/`MULHSU`/`MULHU`) and 32-cycle restoring divider (`DIV`/`DIVU`/`REM`/`REMU`).
- **On-Chip Dual-Port Memory ([`iram.sv`](rtl/iram.sv), [`dram.sv`](rtl/dram.sv), [`vram.sv`](rtl/vram.sv)):** Total `44 / 50` `RAMB36E1` (`32 KB` dual-port-read IRAM for code + `.rodata`, `64 KB` true dual-port DRAM shared with SPI, `76.8 KB` dual-clock `640×480 @ 2bpp` VRAM).
- **Peripherals ([`spi_slave.sv`](rtl/spi_slave.sv), [`vga_ctrl.sv`](rtl/vga_ctrl.sv), [`clk_gen.sv`](rtl/clk_gen.sv), [`seven_seg_mux.sv`](rtl/seven_seg_mux.sv)):** Mode-0 SPI slave synchronized via `(* ASYNC_REG = "TRUE" *)` chains, VESA 640×480 VGA telemetry controller, and MMCM clock generator wired in [`basys3_top.sv`](rtl/basys3_top.sv).

---

## Memory Map, MMIO & SPI Protocol

### Address Space
| Base Address | Region | Access | Purpose |
|---|---|---|---|
| `0x0000_0000` | `iram` (`32 KB`) | IFetch + Port B RO | Program instructions & `.rodata` ML weight/input pools |
| `0x1000_0000` | `dram` (`64 KB`) | CPU Port A + SPI Port B | Stack, `.bss`, mailbox (`0x1000_0000`), SPI input vector (`0x1000_0100`) |
| `0x2000_0000` | `MMIO` | CPU RW / RO | `0x00` LED, `0x04` 7-Seg, `0x08` SW, `0x0C` SPI Status, `0x10` SPI ACK/IRQ |
| `0x3000_0000` | `vram` (`76.8 KB`) | CPU Port A + VGA Port B | `640×480 @ 2 bpp` framebuffer (`40` words/row, 4-color RGB444 telemetry) |

### Mode-0 SPI Slave Commands (Pmod `JA`: `J1=CS_n`, `L2=MOSI`, `J2=MISO`, `G2=SCLK`, `H1=DONE_IRQ`)
| Command | Frame Bytes (MSB-first, Mode 0) | Description |
|---|---|---|
| `0x01` `WRITE_DRAM` | `[0x01, addr_hi, addr_lo, d0, d1, ...]` | Stream bytes into `dram` Port B with auto-increment |
| `0x02` `READ_DRAM` | `[0x02, addr_hi, addr_lo, 0x00, d0, ...]` | Read bytes from `dram` Port B after 1 dummy turnaround byte |
| `0x03` `WRITE_CTRL` | `[0x03, ctrl]` | `ctrl[0]=start_req`, `ctrl[1]=mode_simd`, `ctrl[2]=clear_done` |
| `0x04` `READ_STATUS` | `[0x04, 0x00, status, rx_cnt, 0xA1]` | Read `{cs_busy, mode_simd, start_req, done}`, RX count, and `0xA1` ID |

---

## Design Verification (Phase 5 UVM + SVA)

- **Assertions ([`tb/sva/rv32_assertions.sv`](tb/sva/rv32_assertions.sv)):** Bound via `bind` onto `rv32im_pipe_core` (`x0 == 0`, load-use stall & bubble injection, branch redirect flushes, multi-cycle EX freeze, zero X-propagation) and `spi_slave` (single-cycle CDC edge-detector pulses, idle `MISO == 0`, 1-hot DRAM byte-write enables).
- **Constrained-Random UVM ([`tb/uvm/`](tb/uvm/rv32_uvm_pkg.sv)):** Weighted instruction generator targeting dense RAW forwarding (`x1..x6`), back-to-back load-use + `mac4.s8` hazards, `0x7F`/`0x80` saturation boundaries, and concurrent randomized Mode-0 SPI bursts.
- **Golden Scoreboard & Coverage ([`rv32_uvm_scb_cov.svh`](tb/uvm/rv32_uvm_scb_cov.svh)):** Cycle-accurate RV32IM + `mac4.s8` ISS checks every retired `wb_pc`/`wb_rd_addr`/`wb_rd_data`, paired with a shadow SPI DRAM verifier and SystemVerilog `covergroup` cross-coverage (`98.27%` CPU, `100.00%` SPI, `99.13%` average).

---

## Quick Start & Reproducing Builds

### 1. Verilator Simulation & Official RISC-V Compliance (WSL2 / Linux)
```bash
# Check toolchain (Verilator, GTKWave, riscv64-unknown-elf-gcc, QEMU, Vivado)
make phase0-check

# Run all unit, pipeline, benchmark (6.34x speedup), and SPI/VGA co-sim tests
make sim-phase1 sim-phase2 sim-phase3 sim-phase4

# Run all 47 official riscv-arch-test (RV32I + RV32M) signature checks
make arch-test
```

### 2. Phase 5 UVM + SVA Regression (Windows PowerShell + Vivado `xsim`)
```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_phase5_uvm.ps1
```

### 3. Vivado Synthesis, Implementation & Bitstream (`xc7a35tcpg236-1`)
```powershell
# Headless Phase 4 bitstream + timing/CDC/utilization/DRC reports -> sim\vivado_phase4\
C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\vivado_synth_phase4.tcl

# Generate / refresh full Vivado GUI project (.xpr) with RTL, constraints, TBs, and UVM
C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\create_vivado_proj.tcl
```

---

## Repository Structure
```text
├── constraints/basys3.xdc          # Digilent Basys 3 pins, 100 MHz clock, Pmod JA, VGA, CDC false paths
├── docs/images/                    # Hardware & waveform showcase images referenced by README.md
├── fw/                             # Bare-metal C & RISC-V assembly firmware (crt0.S, link.ld, phase1..4 .c/.hex)
├── rtl/                            # Synthesizable SystemVerilog RTL (RV32IM core, mac4.s8, SPI CDC, VGA, BRAM)
├── scripts/                        # Vivado batch synth, GUI project generator, UVM runner, arch-test harness
├── tb/sva/                         # Bound SystemVerilog Assertions (rv32_core_sva, spi_cdc_sva)
├── tb/unit/ & tb/arch_test/        # Verilator unit, SoC benchmark, and riscv-arch-test runners
└── tb/uvm/                         # UVM 1.2 constrained-random environment, golden ISS, SPI BFM & coverage
```
