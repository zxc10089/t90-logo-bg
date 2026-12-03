/* logo_bg_v12 链接脚本：钩子固定在 0x0801E800（配置页 0x0801F000 之前的 2 KiB 页） */
ENTRY(logo_bg_hook)

MEMORY
{
  PAGE (rx) : ORIGIN = 0x0801E800, LENGTH = 0x800
}

SECTIONS
{
  .text : {
    KEEP(*(.text.logo_bg_hook))
    *(.text)
    *(.text.*)
    *(.rodata)
    *(.rodata.*)
  } > PAGE

  /DISCARD/ : {
    *(.ARM.exidx*)
    *(.ARM.attributes)
    *(.comment)
    *(.note*)
  }
}
