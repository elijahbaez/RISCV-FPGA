OUTPUT_ARCH( "riscv" )
ENTRY(rvtest_entry_point)

SECTIONS
{
  . = 0x80000000;
  .text.init : { *(.text.init) }
  . = ALIGN(0x100);
  .text : { *(.text) *(.text.*) }
  . = ALIGN(0x100);
  .rodata : { *(.rodata) *(.rodata.*) }
  . = ALIGN(0x100);
  .data : { *(.data) *(.data.*) }
  .data.string : { *(.data.string) }
  .bss : { *(.bss) *(.bss.*) *(COMMON) }
  _end = .;
}
