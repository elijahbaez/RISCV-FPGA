    .section .text
    .globl _start
_start:
    # DRAM base in s0 (0x1000_0000)
    lui   s0, 0x10000

    # Test x0 hardwiring
    addi  x0, x0, 123
    bne   x0, x0, fail_1

    # Test LUI & AUIPC
    lui   t0, 0x12345
    addi  t0, t0, 0x678
    lui   t1, 0x12345
    ori   t1, t1, 0x678
    bne   t0, t1, fail_2

    auipc t0, 0
    la    t1, _auipc_ref
_auipc_ref:
    addi  t0, t0, 12            # auipc (4B) + la pseudoinstruction (8B) before _auipc_ref
    bne   t0, t1, fail_3

    # Test I-type ALU ops
    addi  t0, x0, -10           # -10 = 0xFFFFFFF6
    slti  t1, t0, -5            # 1
    beq   t1, x0, fail_4
    sltiu t1, t0, 10            # 0 (unsigned -10 > 10)
    bne   t1, x0, fail_5
    xori  t1, t0, -1            # ~(-10) = 9
    addi  t2, x0, 9
    bne   t1, t2, fail_6
    andi  t1, t2, 0x05          # 9 & 5 = 1
    addi  t3, x0, 1
    bne   t1, t3, fail_7

    slli  t1, t3, 31            # 0x8000_0000
    srai  t2, t1, 3             # 0xF000_0000 (arith shift)
    lui   t4, 0xF0000
    bne   t2, t4, fail_8
    srli  t2, t1, 4             # 0x0800_0000 (logical shift)
    lui   t4, 0x08000
    bne   t2, t4, fail_9

    # Test R-type ALU ops
    addi  t0, x0, 15
    addi  t1, x0, -3
    add   t2, t0, t1            # 12
    addi  t3, x0, 12
    bne   t2, t3, fail_10
    sub   t2, t0, t1            # 18
    addi  t3, x0, 18
    bne   t2, t3, fail_11
    slt   t2, t1, t0            # -3 < 15 -> 1
    beq   t2, x0, fail_12
    sltu  t2, t1, t0            # unsigned -3 < 15 -> 0
    bne   t2, x0, fail_13
    xor   t2, t0, t3            # 15 ^ 18 = 29
    addi  t4, x0, 29
    bne   t2, t4, fail_14
    or    t2, t0, t3            # 15 | 18 = 31
    addi  t4, x0, 31
    bne   t2, t4, fail_15
    and   t2, t0, t3            # 15 & 18 = 2
    addi  t4, x0, 2
    bne   t2, t4, fail_16
    sll   t2, t0, t4            # 15 << 2 = 60
    addi  t4, x0, 60
    bne   t2, t4, fail_17
    addi  t3, x0, -16
    addi  t4, x0, 2
    sra   t2, t3, t4            # -16 >>> 2 = -4
    addi  t5, x0, -4
    bne   t2, t5, fail_18
    srl   t2, t3, t4            # 0xFFFFFFF0 >> 2 = 0x3FFFFFFC
    lui   t5, 0x40000
    addi  t5, t5, -4
    bne   t2, t5, fail_19

    # Test remaining branches (BLT, BGE, BLTU, BGEU)
    addi  t0, x0, -5
    addi  t1, x0, 5
    blt   t0, t1, 1f
    j     fail_20
1:  bge   t0, t1, fail_20
    bge   t1, t0, 2f
    j     fail_20
2:  bltu  t1, t0, 3f            # 5 < unsigned(-5)
    j     fail_21
3:  bgeu  t0, t1, 4f
    j     fail_21

4:  # Test JAL and JALR (including LSB clear on JALR)
    jal   ra, sub_fn
    addi  t4, x0, 99
    bne   a0, t4, fail_22

    la    t0, jalr_target
    ori   t0, t0, 1             # set LSB to test masking bit 0
    jalr  ra, 0(t0)
_after_jalr:
    j     fail_23
jalr_target:
    # ra must point to instruction after jalr (_after_jalr)
    la    t1, _after_jalr
    bne   ra, t1, fail_24

    # Test SW, SH, SB and LW, LH, LHU, LB, LBU
    lui   t0, 0x80018
    addi  t0, t0, 0x080         # 0x8001_8080 -> byte0=0x80, half0=0x8080? Wait:
    # Use clean pattern: 0x8001_0080
    lui   t0, 0x80010
    addi  t0, t0, 0x080         # 0x8001_0080 (actually build 0x1234_8001? Let's build 0x8001_8080 via upper/lower)
    # Build 0x1180_8001 at 0x1000_0020 (scratch)
    lui   t0, 0x11808
    sw    t0, 32(s0)            # scratch = 0x1180_8000
    addi  t1, x0, 1
    sb    t1, 32(s0)            # byte0=0x01, byte1=0x80 -> half0=0x8001, word=0x1180_8001
    lb    t2, 33(s0)            # byte1 = 0x80 -> sext 0xFFFF_FF80
    sw    t2, 8(s0)             # mem[2]
    lbu   t2, 33(s0)            # 0x0000_0080
    sw    t2, 12(s0)            # mem[3]
    lh    t2, 32(s0)            # half0 = 0x8001 -> sext 0xFFFF_8001
    sw    t2, 16(s0)            # mem[4]
    lhu   t2, 32(s0)            # 0x0000_8001
    sw    t2, 20(s0)            # mem[5]

    # Test SB + SH merge -> 0x1234_ABCD at mem[6] (offset 24)
    lui   t0, 0x12340
    sw    t0, 24(s0)
    addi  t1, x0, 0xCD
    sb    t1, 24(s0)
    addi  t1, x0, 0xAB
    sb    t1, 25(s0)
    # Also test SH on upper halfword of offset 24
    lui   t2, 0x12340
    srli  t2, t2, 16            # 0x0000_1234
    sh    t2, 26(s0)            # mem[6] = 0x1234_ABCD
    lw    t3, 24(s0)
    lui   t4, 0x1234B
    addi  t4, t4, -0x433        # 0x1234B000 - 0x433 = 0x1234ABCD
    bne   t3, t4, fail_25

    fence

    # Write PASS magic 0x600D_CAFE to mem[0]
    lui   t0, 0x600DD
    addi  t0, t0, -0x502        # 0x600DD000 - 0x502 = 0x600DCAFE
    sw    t0, 0(s0)
    sw    x0, 4(s0)
    ebreak

sub_fn:
    addi  a0, x0, 99
    jalr  x0, 0(ra)

fail_1:  addi t6, x0, 1;  j fail_done
fail_2:  addi t6, x0, 2;  j fail_done
fail_3:  addi t6, x0, 3;  j fail_done
fail_4:  addi t6, x0, 4;  j fail_done
fail_5:  addi t6, x0, 5;  j fail_done
fail_6:  addi t6, x0, 6;  j fail_done
fail_7:  addi t6, x0, 7;  j fail_done
fail_8:  addi t6, x0, 8;  j fail_done
fail_9:  addi t6, x0, 9;  j fail_done
fail_10: addi t6, x0, 10; j fail_done
fail_11: addi t6, x0, 11; j fail_done
fail_12: addi t6, x0, 12; j fail_done
fail_13: addi t6, x0, 13; j fail_done
fail_14: addi t6, x0, 14; j fail_done
fail_15: addi t6, x0, 15; j fail_done
fail_16: addi t6, x0, 16; j fail_done
fail_17: addi t6, x0, 17; j fail_done
fail_18: addi t6, x0, 18; j fail_done
fail_19: addi t6, x0, 19; j fail_done
fail_20: addi t6, x0, 20; j fail_done
fail_21: addi t6, x0, 21; j fail_done
fail_22: addi t6, x0, 22; j fail_done
fail_23: addi t6, x0, 23; j fail_done
fail_24: addi t6, x0, 24; j fail_done
fail_25: addi t6, x0, 25; j fail_done

fail_done:
    sw    t6, 4(s0)
    sw    x0, 0(s0)
    ebreak
