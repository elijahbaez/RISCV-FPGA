#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH_REPO="${ROOT_DIR}/sim/riscv-arch-test"
OUT_DIR="${ROOT_DIR}/sim/arch_test"
mkdir -p "${OUT_DIR}"

if [[ ! -d "${ARCH_REPO}/riscv-test-suite/rv32i_m" ]]; then
  echo "[FAIL] riscv-arch-test not found at ${ARCH_REPO}. Clone tag 3.10.0 into sim/riscv-arch-test first."
  exit 1
fi

if ! command -v qemu-system-riscv32 >/dev/null 2>&1; then
  echo "[FAIL] qemu-system-riscv32 not found. Install qemu-system-riscv in WSL2."
  exit 1
fi

RISCV_PREFIX="${RISCV_PREFIX:-}"
if [[ -z "${RISCV_PREFIX}" ]]; then
  if command -v riscv32-unknown-elf-gcc >/dev/null 2>&1; then
    RISCV_PREFIX="riscv32-unknown-elf-"
  else
    RISCV_PREFIX="riscv64-unknown-elf-"
  fi
fi
RISCV_GCC="${RISCV_PREFIX}gcc"
RISCV_OBJCOPY="${RISCV_PREFIX}objcopy"

echo "=== Building Verilator Compliance Runner (Varch_tb) ==="
verilator --binary --timing -Wall -Wno-DECLFILENAME --assert \
  -Mdir "${OUT_DIR}/obj_arch" -o Varch_tb \
  "${ROOT_DIR}/rtl/rv32_pkg.sv" \
  "${ROOT_DIR}/rtl/pc_reg.sv" \
  "${ROOT_DIR}/rtl/imm_gen.sv" \
  "${ROOT_DIR}/rtl/regfile.sv" \
  "${ROOT_DIR}/rtl/alu.sv" \
  "${ROOT_DIR}/rtl/control_unit.sv" \
  "${ROOT_DIR}/rtl/hazard_unit.sv" \
  "${ROOT_DIR}/rtl/mul_unit.sv" \
  "${ROOT_DIR}/rtl/mac4_unit.sv" \
  "${ROOT_DIR}/rtl/csr_unit.sv" \
  "${ROOT_DIR}/rtl/rv32im_pipe_core.sv" \
  "${ROOT_DIR}/tb/arch_test/arch_tb.sv" >/dev/null

TESTS=()
for suite in I M; do
  for f in "${ARCH_REPO}/riscv-test-suite/rv32i_m/${suite}/src/"*.S; do
    TESTS+=("${suite}:$(basename "${f}" .S):${f}")
  done
done

total=${#TESTS[@]}
passed=0
failed=0

echo "=== Running ${total} Official riscv-arch-test RV32I/M Tests ==="
for entry in "${TESTS[@]}"; do
  suite="${entry%%:*}"
  rest="${entry#*:}"
  name="${rest%%:*}"
  src="${rest#*:}"
  tag="${suite}_${name}"

  elf="${OUT_DIR}/${tag}.elf"
  bin="${OUT_DIR}/${tag}.bin"
  hex="${OUT_DIR}/${tag}.hex"
  dut_sig="${OUT_DIR}/${tag}.dut.sig"
  ref_sig="${OUT_DIR}/${tag}.ref.sig"

  "${RISCV_GCC}" -march=rv32im_zicsr -mabi=ilp32 -mno-relax -static -mcmodel=medany \
    -fvisibility=hidden -nostdlib -nostartfiles -DXLEN=32 -DTEST_CASE_1=1 \
    -I"${ROOT_DIR}/tb/arch_test" \
    -I"${ARCH_REPO}/riscv-test-suite/env" \
    -T "${ROOT_DIR}/tb/arch_test/link.ld" \
    "${src}" -o "${elf}"

  "${RISCV_OBJCOPY}" -O binary "${elf}" "${bin}"
  python3 "${ROOT_DIR}/scripts/bin2hex.py" "${bin}" "${hex}"

  if ! "${OUT_DIR}/obj_arch/Varch_tb" +HEX="${hex}" +SIG="${dut_sig}" >/dev/null; then
    echo "[FAIL] ${suite}/${name} (simulation error)"
    failed=$((failed + 1))
    continue
  fi

  timeout 10s qemu-system-riscv32 -M virt -cpu rv32,c=false -nographic -monitor none -bios none \
    -kernel "${elf}" | tr -d '\r' > "${ref_sig}"

  if [[ ! -s "${ref_sig}" ]] || ! diff -u "${ref_sig}" "${dut_sig}" >/dev/null; then
    echo "[FAIL] ${suite}/${name} (signature mismatch)"
    diff -u "${ref_sig}" "${dut_sig}" | head -n 20 || true
    failed=$((failed + 1))
  else
    lines=$(wc -l < "${dut_sig}")
    echo "[PASS] ${suite}/${name} (${lines} signature words matched)"
    passed=$((passed + 1))
  fi
done

echo "=== Summary: ${passed}/${total} PASSED, ${failed} FAILED ==="
if [[ ${failed} -ne 0 ]]; then
  exit 1
fi
