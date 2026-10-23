ENTRY(_start)

PHDRS
{
    text PT_LOAD;
    rodata PT_LOAD;
    data PT_LOAD;
}

SECTIONS
{
  . = 0xffffffffc0000000;

  PROVIDE(kernel_start = .);
  .text ALIGN(0x200000):
  {
      PROVIDE(text_start = .);
      *(.text.start)
      *(.text .text.*)
  }: text
  PROVIDE(text_end = .);

  .rodata ALIGN(0x200000):
  {
      PROVIDE(ro_data_start = .);
      *(.rodata .rodata.*)
  }: rodata
  PROVIDE(ro_data_end = .);

  .data ALIGN(0x200000):
  {
      PROVIDE(data_start = .);
      *(.data .data.*)
      PROVIDE(data_end = .);

      . = ALIGN(0x1000);
      *(.init_stack)
      PROVIDE(init_stack_end = .);

      PROVIDE(bss_start = .);
      *(.bss .bss.*)
      PROVIDE(bss_end = .);
  }: data
  . = ALIGN(0x1000);
  PROVIDE(kernel_end = .);

  /DISCARD/ : {
      *(.eh_frame*)
      *(.note .note.*)
  }
}

