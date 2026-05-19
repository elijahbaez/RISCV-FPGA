    .section .text
    .globl _start
_start:
    lui   s0, 0x10000           # DRAM base = 0x1000_0000

    # Read initial cycle/instret counters
    csrr  s1, mcycle
    csrr  s2, minstret

    # 1. Back-to-back mac4.s8 accumulation (EX->EX accumulator forwarding on rd!)
    # a = {4, 3, 2, 1} = 0x04030201
    # b = {8, 7, 6, 5} = 0x08070605 -> dot = 70
    li    t0, 0x04030201
    li    t1, 0x08070605
    li    a0, 100
    .insn r 0x0b, 0, 0, a0, t0, t1  # 100 + 70 = 170
    .insn r 0x0b, 0, 0, a0, t0, t1  # 170 + 70 = 240
    .insn r 0x0b, 0, 0, a0, t0, t1  # 240 + 70 = 310
    li    t2, 310
    bne   a0, t2, fail

    # 2. Signed INT8 boundary: -128 * -128 * 4 = +65536
    li    t0, 0x80808080
    li    a0, 0
    .insn r 0x0b, 0, 0, a0, t0, t0
    li    t2, 65536
    bne   a0, t2, fail

    # 3. Load-use directly into mac4.s8 accumulator rd and rs1!
    li    t0, 50
    sw    t0, 32(s0)
    li    t1, 0x01010101
    sw    t1, 36(s0)
    li    t2, 0x02030405        # sum = 2+3+4+5 = 14
    lw    a0, 32(s0)
    .insn r 0x0b, 0, 0, a0, t1, t2  # load-use on rd (50 + 14 = 64)
    lw    t3, 36(s0)
    .insn r 0x0b, 0, 0, a0, t3, t2  # load-use on rs1 (64 + 14 = 78)
    li    t4, 78
    bne   a0, t4, fail

    # 4. Verify mcycle and minstret progressed properly
    csrr  s3, mcycle
    csrr  s4, minstret
    sub   s5, s3, s1            # delta cycles
    sub   s6, s4, s2            # delta instret
    beq   s5, x0, fail
    beq   s6, x0, fail
    bltu  s5, s6, fail          # cycles must be >= instret

    # Write PASS magic 0x600D_A151 to mem[0]
    li    t0, 0x600DA151
    sw    t0, 0(s0)
    ebreak

fail:
    sw    x0, 0(s0)
    ebreak
