    .section .text
    .globl _start
_start:
    lui   s0, 0x10000           # DRAM base = 0x1000_0000

    # 1. Back-to-back EX-to-EX RAW forwarding chain (no NOPs!)
    addi  t0, x0, 10
    addi  t1, t0, 5             # 15 (EX->EX)
    add   t2, t1, t0            # 25 (EX->EX + MEM->EX)
    sub   t3, t2, t1            # 10 (EX->EX + MEM->EX)
    xor   t4, t3, t2            # 10 ^ 25 = 19
    addi  t5, x0, 19
    bne   t4, t5, fail

    # 2. Load-use -> ALU, Load-use -> Store, Load-use -> Branch (no NOPs!)
    addi  t0, x0, 42
    sw    t0, 64(s0)
    lw    t1, 64(s0)
    addi  t2, t1, 8             # load-use stall -> 50
    addi  t5, x0, 50
    bne   t2, t5, fail

    lw    t3, 64(s0)
    sw    t3, 68(s0)            # load-use into store data!
    lw    t4, 68(s0)
    bne   t4, t0, fail          # load-use into branch operand!

    # 3. Taken branch shadow flush test (must squash BOTH sw and ebreak!)
    sw    x0, 72(s0)
    beq   t0, t0, skip_shadow
    sw    t0, 72(s0)            # wrong-path #1 (ID)
    ebreak                      # wrong-path #2 (IF)
skip_shadow:
    lw    t1, 72(s0)
    bne   t1, x0, fail          # if wrong-path sw executed, mem[72] != 0!

    # 4. Back-to-back ALU -> JALR forwarding
    la    t0, j_tgt
    addi  t0, t0, 4
    jalr  ra, -4(t0)            # EX-to-EX forwarded rs1!
    j     fail
j_tgt:

    # 5. RV32M tests (back-to-back MUL->MUL->ADD + load-use->MUL + DIV/REM)
    addi  t0, x0, -7
    addi  t1, x0, 6
    mul   t2, t0, t1            # -42
    mul   t3, t2, t1            # -252 (EX->EX into MUL!)
    addi  t4, t3, 252           # 0 (EX->EX from MUL!)
    bne   t4, x0, fail

    # Load-use directly into MUL
    addi  t0, x0, 12
    sw    t0, 76(s0)
    lw    t1, 76(s0)
    mul   t2, t1, t1            # 144
    addi  t5, x0, 144
    bne   t2, t5, fail

    # MULH / MULHSU / MULHU
    lui   t0, 0x80000           # -2^31
    addi  t1, x0, 4
    mulh  t2, t0, t1            # -2
    addi  t5, x0, -2
    bne   t2, t5, fail

    addi  t0, x0, -1
    lui   t1, 0x80000           # 0x8000_0000 unsigned
    mulhsu t2, t0, t1           # -1 (upper 32 bits of -0x8000_0000)
    addi  t5, x0, -1
    bne   t2, t5, fail

    addi  t0, x0, -1
    mulhu t2, t0, t0            # 0xFFFF_FFFE
    addi  t5, x0, -2
    bne   t2, t5, fail

    # DIV / DIVU / REM / REMU + div-by-zero + signed overflow
    addi  t0, x0, -20
    addi  t1, x0, 3
    div   t2, t0, t1            # -6
    rem   t3, t0, t1            # -2
    addi  t5, x0, -6
    bne   t2, t5, fail
    addi  t5, x0, -2
    bne   t3, t5, fail

    divu  t2, t0, t1            # 0x5555_554E
    remu  t3, t0, t1            # 2
    addi  t5, x0, 2
    bne   t3, t5, fail

    div   t2, t0, x0            # -1
    addi  t5, x0, -1
    bne   t2, t5, fail

    lui   t0, 0x80000
    div   t2, t0, t5            # overflow -> 0x8000_0000
    bne   t2, t0, fail

    # Write PASS magic 0x600D_F00D to mem[0]
    lui   t0, 0x600DF
    addi  t0, t0, 0x00D
    sw    t0, 0(s0)
    ebreak

fail:
    sw    x0, 0(s0)
    ebreak
