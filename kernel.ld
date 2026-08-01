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
  PROVIDE(text_start = .);
  .text ALIGN(0x200000):
  {
      *(.text.start)
      *(.text .text.*)
  }: text
  PROVIDE(text_end = .);

  PROVIDE(ro_data_start = .);
  .rodata ALIGN(0x200000):
  {
      *(.rodata .rodata.*)
  }: rodata
  PROVIDE(ro_data_end = .);

  PROVIDE(data_start = .);
  .data ALIGN(0x200000):
  {
      *(.data .data.*)
  }: data
  PROVIDE(data_end = .);

  .init_stack ALIGN(0x200000) (NOLOAD):
  {
      *(.init_stack)
  }: data
  PROVIDE(init_stack_end = .);

  PROVIDE(bss_start = .);
  .bss ALIGN(0x200000) (NOLOAD):
  {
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

