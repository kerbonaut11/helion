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

  .text ALIGN(0x1000):
  {
      *(.text.start)
      *(.text .text.*)
      . = ALIGN(0x1000);
      *(.bootstrap_driver)
  }: text

  .rodata ALIGN(0x1000):
  {
      *(.rodata .rodata.*)
  }: rodata

  .data ALIGN(0x1000):
  {
      *(.data .data.*)
  }: data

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

