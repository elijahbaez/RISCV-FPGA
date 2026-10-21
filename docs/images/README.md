# Project Screenshots & Hardware Media (`docs/images/`)

Drop your captured photos and screenshots into this folder using the exact filenames below so `README.md` renders them automatically on GitHub:

1. **`basys3_hardware_vga.jpg`** (or `.png` — update the link extension in `README.md` if needed)
   - Digilent Basys 3 running the bitstream + VGA/HDMI monitor displaying the **640×480 live telemetry dashboard** (Scalar vs. `mac4.s8` cycle bars, IPC, speedup, and 7-segment display).
2. **`vivado_implementation_timing.png`**
   - Vivado Post-Route **Timing Summary** (`clk_sys WNS = +0.390 ns`, `clk_pix WNS = +30.917 ns`) and/or **Device / Utilization View** (`44/50 RAMB36E1`, `8/90 DSP48E1`).
3. **`uvm_xsim_regression.png`**
   - Vivado `xsim` console / waveform showing the Phase 5 UVM + SVA `rv32_stress_test` summary (`100.00%` coverage, `0` mismatches).
4. **`verilator_surfer.png`**
   - Surfer waveform capture of `sim/unit/rv32im_pipe_tb.vcd` showing pipeline forwarding, load-use stalls, and `mac4.s8` execution.
