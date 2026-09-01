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
  }: data
  PROVIDE(data_end = .);

  .init_stack ALIGN(0x200000) (NOLOAD):
  {
      *(.init_stack)
  }: data
  PROVIDE(init_stack_end = .);

  .bss ALIGN(0x200000) (NOLOAD):
  {
      PROVIDE(bss_start = .);
      *(.bss .bss.*)
      *(COMMON)
  }: data
  PROVIDE(bss_end = .);
  PROVIDE(kernel_end = .);

   
  /DISCARD/ : {
      *(.eh_frame*)
      *(.note .note.*)
  }
}

