/* logo_bg_v33 链接脚本：钩子固定在 0x0801E900
 * 新官方镜像（2026-11-30）结束于 0x0801E89C，配置页 0x0801F000 之前仍为空闲区。
 * 0x0801E900 + 1588 B = 0x0801EF34，开关字节 0x0801EFFE，均有富余。 */
ENTRY(logo_bg_hook)

MEMORY
{
  PAGE (rx) : ORIGIN = 0x0801E900, LENGTH = 0x800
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
