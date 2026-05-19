ENTRY(_start)

MEMORY
{
  IRAM (rx)  : ORIGIN = 0x00000000, LENGTH = 32K
  DRAM (rwx) : ORIGIN = 0x10000000, LENGTH = 64K
}

SECTIONS
{
  .text :
  {
    *(.text.init)
    *(.text*)
    *(.rodata*)
    . = ALIGN(4);
  } > IRAM

  .bss (NOLOAD) :
  {
    . = ALIGN(4);
    _bss_start = .;
    *(.bss*)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > DRAM

  _stack_top = ORIGIN(DRAM) + LENGTH(DRAM);
}
