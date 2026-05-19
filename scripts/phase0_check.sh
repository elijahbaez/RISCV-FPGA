#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIM_DIR="${ROOT_DIR}/sim/phase0"
mkdir -p "${SIM_DIR}"

echo "=== Phase 0 Toolchain & Environment Verification ==="

# 1. Directory structure check
for d in rtl tb/uvm tb/sva tb/unit fw constraints scripts sim; do
  if [[ ! -d "${ROOT_DIR}/${d}" ]]; then
    echo "[FAIL] Missing directory: ${d}"
    exit 1
  fi
done
echo "[PASS] Project directory structure verified."

# 2. Verilator check + SystemVerilog smoke simulation
if ! command -v verilator >/dev/null 2>&1; then
  echo "[FAIL] verilator not found in PATH."
  exit 1
fi
echo "[INFO] $(verilator --version)"

cat > "${SIM_DIR}/smoke_sv.sv" << 'EOF'
module smoke_sv;
  logic clk = 1'b0;
  logic [7:0] acc = 8'd0;

  initial begin
    forever #5 clk = ~clk;
  end

  always_ff @(posedge clk) begin
    acc <= acc + 8'd10;
  end

  initial begin
    $dumpfile("sim/phase0/smoke_sv.vcd");
    $dumpvars(0, smoke_sv);
    repeat (4) @(posedge clk);
    #1;
    assert (acc == 8'd40) else $fatal(1, "Expected acc==40, got %0d", acc);
    $display("[PASS] Verilator SystemVerilog + SVA assert + VCD smoke test passed (acc=%0d).", acc);
    $finish;
  end
endmodule
EOF

verilator --binary --timing -Wall --assert --trace \
  -Mdir "${SIM_DIR}/obj_dir" \
  -o Vsmoke_sv \
  "${SIM_DIR}/smoke_sv.sv" >/dev/null

(cd "${ROOT_DIR}" && "${SIM_DIR}/obj_dir/Vsmoke_sv")
if [[ ! -s "${SIM_DIR}/smoke_sv.vcd" ]]; then
  echo "[FAIL] VCD waveform was not generated."
  exit 1
fi
echo "[PASS] VCD trace generated at sim/phase0/smoke_sv.vcd."

# 3. GTKWave check
if ! command -v gtkwave >/dev/null 2>&1; then
  echo "[FAIL] gtkwave not found in PATH."
  exit 1
fi
echo "[PASS] GTKWave installed: $(gtkwave --version | head -n 1)"

# 4. RISC-V RV32IM GCC cross-compilation smoke test
RISCV_PREFIX="${RISCV_PREFIX:-}"
if [[ -z "${RISCV_PREFIX}" ]]; then
  if command -v riscv32-unknown-elf-gcc >/dev/null 2>&1; then
    RISCV_PREFIX="riscv32-unknown-elf-"
  elif command -v riscv64-unknown-elf-gcc >/dev/null 2>&1; then
    RISCV_PREFIX="riscv64-unknown-elf-"
  else
    echo "[FAIL] Neither riscv32-unknown-elf-gcc nor riscv64-unknown-elf-gcc found."
    exit 1
  fi
fi

RISCV_GCC="${RISCV_PREFIX}gcc"
RISCV_OBJDUMP="${RISCV_PREFIX}objdump"
RISCV_OBJCOPY="${RISCV_PREFIX}objcopy"

echo "[INFO] Using RISC-V compiler: $(${RISCV_GCC} --version | head -n 1)"

cat > "${SIM_DIR}/smoke_fw.c" << 'EOF'
int _start(int a, int b) {
    return a * b + 7;
}
EOF

"${RISCV_GCC}" -march=rv32im -mabi=ilp32 -O2 -ffreestanding -nostdlib -nostartfiles \
  -Wl,-Ttext=0x00000000 -o "${SIM_DIR}/smoke_fw.elf" "${SIM_DIR}/smoke_fw.c"

"${RISCV_OBJCOPY}" -O binary "${SIM_DIR}/smoke_fw.elf" "${SIM_DIR}/smoke_fw.bin"

if ! "${RISCV_OBJDUMP}" -f "${SIM_DIR}/smoke_fw.elf" | grep -q "elf32-littleriscv"; then
  echo "[FAIL] Expected elf32-littleriscv output."
  exit 1
fi

if ! "${RISCV_OBJDUMP}" -d "${SIM_DIR}/smoke_fw.elf" | grep -qE "\bmul\b"; then
  echo "[FAIL] Expected RV32M 'mul' instruction in disassembly."
  "${RISCV_OBJDUMP}" -d "${SIM_DIR}/smoke_fw.elf"
  exit 1
fi
echo "[PASS] RISC-V RV32IM bare-metal compile + elf32-littleriscv + 'mul' codegen verified."

# 5. Vivado / xsim check (supports WSL native or default Windows install paths)
VIVADO_BIN=""
if command -v vivado >/dev/null 2>&1; then
  VIVADO_BIN="$(command -v vivado)"
elif command -v vivado.bat >/dev/null 2>&1; then
  VIVADO_BIN="$(command -v vivado.bat)"
else
  for candidate in \
    /mnt/c/AMDDesignTools/*/Vivado/bin/vivado.bat \
    /mnt/c/AMDDesignTools/Vivado/*/bin/vivado.bat \
    /mnt/c/Xilinx/Vivado/*/bin/vivado.bat \
    /mnt/c/Xilinx/*/Vivado/bin/vivado.bat \
    /mnt/c/AMD/Vivado/*/bin/vivado.bat; do
    if [[ -f "${candidate}" ]]; then
      VIVADO_BIN="${candidate}"
      break
    fi
  done
fi

if [[ -n "${VIVADO_BIN}" ]]; then
  VIVADO_DIR="$(dirname "${VIVADO_BIN}")"
  echo "[PASS] Vivado found: ${VIVADO_BIN}"
  for tool in xvlog.bat xelab.bat xsim.bat; do
    if [[ ! -f "${VIVADO_DIR}/${tool}" && ! -f "${VIVADO_DIR}/${tool%.bat}" ]]; then
      echo "[FAIL] Missing simulator binary alongside Vivado: ${tool}"
      exit 1
    fi
  done
  echo "[PASS] Vivado Simulator tools (xvlog, xelab, xsim) found."
else
  echo "[FAIL] AMD Vivado ML Standard Edition not found."
  exit 1
fi

echo "=== Phase 0 Toolchain Checks PASSED ==="
