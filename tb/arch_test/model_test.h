#ifndef _COMPLIANCE_MODEL_H
#define _COMPLIANCE_MODEL_H

#define XLEN 32
#define ALIGNMENT 2

#define RVMODEL_DATA_SECTION \
  .align 4; .global begin_regstate; begin_regstate: \
  .word 128; \
  .align 4; .global end_regstate; end_regstate: \
  .word 4;

// Boot initializes nothing special (all tests run in M-mode / flat 0x80000000 RAM)
#define RVMODEL_BOOT

// Halt macro: dump [begin_signature, end_signature) as 8-hex-digit lines to UART 0x10000000,
// then write 0x5555 to SiFive test finisher 0x00100000 and execute ebreak.
#define RVMODEL_HALT \
  la   t0, begin_signature; \
  la   t1, end_signature; \
  li   t2, 0x10000000; \
1: \
  bgeu t0, t1, 5f; \
  lw   t3, 0(t0); \
  li   t4, 28; \
2: \
  srl  t5, t3, t4; \
  andi t5, t5, 0xF; \
  li   t6, 10; \
  bltu t5, t6, 3f; \
  addi t5, t5, ('a' - 10); \
  j    4f; \
3: \
  addi t5, t5, '0'; \
4: \
  sb   t5, 0(t2); \
  addi t4, t4, -4; \
  bgez t4, 2b; \
  li   t5, '\n'; \
  sb   t5, 0(t2); \
  addi t0, t0, 4; \
  j    1b; \
5: \
  li   t0, 0x00100000; \
  li   t1, 0x00005555; \
  sw   t1, 0(t0); \
6: \
  ebreak; \
  j    6b;

#define RVMODEL_DATA_BEGIN \
  RVMODEL_DATA_SECTION \
  .align ALIGNMENT; \
  .global begin_signature; begin_signature:

#define RVMODEL_DATA_END \
  .global end_signature; end_signature:

#define RVMODEL_IO_INIT
#define RVMODEL_IO_WRITE_STR(_R, _STR)
#define RVMODEL_IO_CHECK()
#define RVMODEL_IO_ASSERT_GPR_EQ(_S, _R, _I)
#define RVMODEL_IO_ASSERT_SFPR_EQ(_F, _R, _I)
#define RVMODEL_IO_ASSERT_DFPR_EQ(_D, _R, _I)

#define RVMODEL_SET_MSW_INT
#define RVMODEL_CLEAR_MSW_INT
#define RVMODEL_CLEAR_MTIMER_INT
#define RVMODEL_CLEAR_MEXT_INT

#endif // _COMPLIANCE_MODEL_H
