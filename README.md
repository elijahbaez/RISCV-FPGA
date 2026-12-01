# RV32IM + `mac4.s8` SoC on Artix-7 (Basys 3)

A 5-stage pipelined RISC-V (`RV32IM` + `Zicsr` + custom `mac4.s8` INT8 SIMD instruction) SoC targeting the Digilent Basys 3 (`xc7a35tcpg236-1`). The core runs out of on-chip dual-port Block RAM at 100 MHz and includes a 2-FF synchronized Mode-0 SPI slave interface for external host offload alongside a 640×480 @ 60 Hz VGA status display.

---

## Block Diagram

```mermaid
flowchart LR
    HOST["SPI Master<br/>(ESP32-S3 / Testbench BFM)<br/>Pmod JA: CS_n, SCLK, MOSI, MISO, DONE"] -->|"2-FF CDC"| SPI["spi_slave<br/>(Mode 0 FSM)"]
    CLK["clk_gen<br/>(MMCME2_BASE)"] -->|"100 MHz"| CORE["rv32im_pipe_core<br/>IF -> ID -> EX -> MEM -> WB"]
    CLK -->|"25.175 MHz"| VGA["vga_ctrl<br/>640x480 @ 60 Hz"]
    CORE <-->|"Port A (Fetch) / Port B (.rodata)"| IRAM["iram (32 KB)<br/>8x RAMB36E1"]
    CORE <-->|"Port A"| DRAM["dram (64 KB)<br/>16x RAMB36E1"]
    SPI <-->|"Port B"| DRAM
    CORE <-->|"Port A (100 MHz)"| VRAM["vram (76.8 KB)<br/>20x RAMB36E1"]
    VRAM -->|"Port B (25.175 MHz)"| VGA
    CORE <-->|"0x2000_xxxx"| MMIO["MMIO / 7-Seg / LEDs / SW"]
```

---

## Hardware & Waveform Captures

### Basys 3 + 640×480 VGA Output
![Basys 3 Running INT8 Telemetry on VGA](docs/images/basys3_hardware_vga.jpg)
Basys 3 running `fw/phase4_soc_fw.hex` over VGA-to-HDMI (`0682` on the 7-segment display matches `06.82X` speedup; `SW0` switches between scalar and `mac4.s8` execution, `SW1` switches the 7-segment view between cycle count and speedup).

### Vivado Post-Route Device & Timing View
![Vivado Post-Route Timing and Device View](docs/images/vivado_implementation_timing.png)
Implemented design on `xc7a35tcpg236-1` (`sim/vivado_phase4/post_route.dcp`).

### Pipeline Forwarding & `mac4.s8` Trace (Verilator + Surfer)
![Verilator Surfer Pipeline Trace](docs/images/verilator_surfer.png)
`sim/unit/rv32im_pipe_tb.vcd` in Surfer showing EX/MEM forwarding (`id_fwd_a/b/c`), stall cycles, and `mac4_unit` results.

### UVM + SVA Multi-Seed Summary (Vivado `xsim`)
![Vivado xsim UVM and SVA Regression](docs/images/uvm_xsim_regression.png)
Output from `scripts/show_uvm_summary.ps1` across seeds `2026`, `777`, and `1337`.

---

## Design Notes

### Pipeline & Custom Instruction (`mac4.s8`)
- Core (`rtl/rv32im_pipe_core.sv`): 5-stage pipeline (`IF`, `ID`, `EX`, `MEM`, `WB`) with a 3-read-port register file (`rtl/regfile.sv`), EX/MEM/WB forwarding and 1-cycle load-use stalling (`rtl/hazard_unit.sv`), and 64-bit `mcycle`/`minstret` counters (`rtl/csr_unit.sv`).
- RV32M (`rtl/mul_unit.sv`): pipelined `DSP48E1` multiplier (`MUL`/`MULH`/`MULHSU`/`MULHU`) and 32-cycle restoring divider (`DIV`/`DIVU`/`REM`/`REMU`).
- `mac4.s8 rd, rs1, rs2` (`rtl/mac4_unit.sv`): decodes `CUSTOM-0` (`0x0B`) to compute `rd = rd + a0*b0 + a1*b1 + a2*b2 + a3*b3` on packed signed bytes. Uses one `MREG` pipeline stage (`1` stall cycle, `2` EX cycles total) with fabric post-DSP adders so the EX stage meets 100 MHz on Artix-7 `-1`.

### Memory Map & SPI Interface
All memories run at 1-cycle synchronous latency on `RAMB36E1` blocks (`44 / 50` used on `xc7a35t`). `vram` (`640×480 @ 2 bpp`, 16 pixels per 32-bit word) uses dual-clock BRAM ports so CPU writes (`100 MHz`) and VGA scanout (`25.175 MHz`) stay isolated.

| Base Address | Block | Width / Size | Access |
|---|---|---|---|
| `0x0000_0000` | `iram` (`8 RAMB36E1`) | `32 KB` | CPU IFetch (Port A), CPU `.rodata` read (Port B) |
| `0x1000_0000` | `dram` (`16 RAMB36E1`) | `64 KB` | CPU R/W (Port A), SPI slave DMA R/W (Port B) |
| `0x2000_0000` | MMIO registers | `32-bit` | `0x00` LEDs, `0x04` 7-seg, `0x08` switches, `0x0C` SPI status, `0x10` SPI ACK/IRQ |
| `0x3000_0000` | `vram` (`20 RAMB36E1`) | `76.8 KB` | CPU R/W (Port A @ 100 MHz), VGA scanout (Port B @ 25.175 MHz) |

The SPI slave (`rtl/spi_slave.sv`) runs Mode 0 (`CPOL=0, CPHA=0`, MSB-first) on Pmod `JA` (`J1=CS_n` with `PULLUP`, `L2=MOSI`, `J2=MISO`, `G2=SCLK`, `H1=DONE_IRQ`), oversampled at 100 MHz through 2-FF `ASYNC_REG` synchronizers:

| Opcode | Frame | Notes |
|---|---|---|
| `0x01` `WRITE_DRAM` | `[0x01, addr_hi, addr_lo, d0, ...]` | Sequential byte writes to `dram` Port B |
| `0x02` `READ_DRAM` | `[0x02, addr_hi, addr_lo, 0x00, d0, ...]` | `1` dummy turnaround byte, then sequential read |
| `0x03` `WRITE_CTRL` | `[0x03, ctrl]` | `bit0`: start request, `bit1`: SIMD mode, `bit2`: clear `DONE` |
| `0x04` `READ_STATUS` | `[0x04, 0x00, status, rx_cnt, 0xA1]` | `status = {4'd0, cs_busy, mode_simd, start_req, done}` |

---

## Verification & Implementation Results

- **INT8 MLP Benchmark:** 2-layer network (`64 -> 16 -> 4`, 1,088 MACs) comparing scalar RV32IM vs. `#define MAC4_S8` with identical output logits (`class = 2`, `scores = [988, 417, 2627, -1095]`):
  - `fw/phase3_ai_bench.c` (`phase3_bench_tb`): `12,233` scalar cycles (`7,862` instret) vs. `1,930` SIMD cycles (`1,231` instret), `6.34x` speedup.
  - `fw/phase4_soc_fw.c` (Basys 3 boot measurement with VGA initialization active): `13,275` scalar cycles vs. `1,945` SIMD cycles, `6.82x` speedup.
- **RISC-V Compliance (`make arch-test`):** `47 / 47` tests passing (`39` RV32I + `8` RV32M) in Verilator against `qemu-system-riscv32` reference signatures.
- **UVM & SVA (`scripts/run_phase5_uvm.ps1`):** Bound SVA modules in `tb/sva/rv32_assertions.sv` (`x0 == 0`, load-use stall/bubble timing, EX stall/flush, X-checks, single-cycle CDC edge pulses, 1-hot SPI byte enables) paired with UVM constrained-random instruction/SPI sequences, an architectural ISS scoreboard, and functional coverage (`tb/uvm/`). Across seeds `2026`, `777`, and `1337`: `34,826` retired instructions (`11,652` / `11,525` / `11,649`), `144` SPI transfers, `0` scoreboard/SVA errors, `98.27%` CPU and `100.00%` SPI coverage (`99.13%` average).
- **Vivado 2026.2 Post-Route (`sim/vivado_phase4/`):**
  - Timing: `clk_sys_raw` (`100 MHz`) `WNS = +0.390 ns`, `clk_pix_raw` (`25.175 MHz`) `WNS = +30.917 ns`, `WHS = +0.072 ns`, `0` failing endpoints (`7,907` total).
  - Utilization: `3,139` LUTs (`15.09%`), `2,082` FFs (`5.00%`), `44 / 50` `RAMB36E1` (`88.00%`), `8 / 90` `DSP48E1` (`8.89%`), `65 / 106` IOBs (`61.32%`).
  - CDC / DRC: `0` CDC warnings (`21 / 21` async inputs `ASYNC_REG` synchronized), `0` DRC errors.

---

## Build & Simulation Commands

### Verilator & `riscv-arch-test` (WSL2 / Linux)
```bash
make phase0-check
make sim-phase1 sim-phase2 sim-phase3 sim-phase4
make arch-test
```

### UVM + SVA Regression (Windows PowerShell + Vivado `xsim`)
```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_phase5_uvm.ps1
powershell -ExecutionPolicy Bypass -File scripts\show_uvm_summary.ps1
```

### Vivado Synthesis, Bitstream & Project Generation (`xc7a35tcpg236-1`)
```powershell
# Headless build -> sim\vivado_phase4\basys3_top.bit + post_route.dcp + reports
C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\vivado_synth_phase4.tcl

# Optional: generate GUI project -> sim\vivado_proj\riscv_fpga.xpr
C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat -mode batch -source scripts\create_vivado_proj.tcl
```

---

## Layout
```text
├── constraints/basys3.xdc          # Basys 3 pinout, clocks, Pmod JA, VGA, CDC false paths
├── docs/                           # Hardware/simulation images and integration notes
├── fw/                             # Bare-metal C/ASM firmware (crt0.S, link.ld, phase1..4)
├── rtl/                            # Synthesizable SystemVerilog RTL
├── scripts/                        # Build, simulation, Vivado project, and compliance scripts
├── tb/sva/                         # Bound SVA property modules
├── tb/unit/ & tb/arch_test/        # Verilator unit/SoC/compliance testbenches
└── tb/uvm/                         # UVM sequences, agents, ISS scoreboard, coverage
```
