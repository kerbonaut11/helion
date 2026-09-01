ENTRY(_start)

PHDRS
{
    text PT_LOAD;
    rodata PT_LOAD;
    data PT_LOAD;
}

SECTIONS
{
  . = 0x10000;

  PROVIDE(text_start = .);
  .text ALIGN(0x1000):
  {
      *(.text.start)
      *(.text .text.*)
  }: text
  PROVIDE(text_size = . - text_start);

  PROVIDE(ro_data_start = .);
  .rodata ALIGN(0x1000):
  {
      *(.rodata .rodata.*)
  }: rodata
  PROVIDE(ro_data_size = . - ro_data_start);

  PROVIDE(data_start = .);
  .data ALIGN(0x1000):
  {
      *(.data .data.*)
  }: data
  PROVIDE(data_size = . - data_start);

  .bss ALIGN(0x1000) (NOLOAD):
  {
      PROVIDE(bss_start = .);
      *(.bss .bss.*)
      *(COMMON)
  }: data
  . = ALIGN(0x1000);
  PROVIDE(bss_size = . - bss_start);

   
  /DISCARD/ : {
      *(.eh_frame*)
      *(.note .note.*)
  }
}

