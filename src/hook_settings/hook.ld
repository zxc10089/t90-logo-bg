/* ===========================================================================
 * hook_settings 链接脚本：整张补丁页 0x0801E89C..0x0801F000（1,892 B）
 *   官方 1.1.7 镜像结束于 0x0801E89C，0x0801F000 是配置页；
 *   0x0801E900 起为原 logo_bg 钩子体（1,588 B），0x0801EF34 起为设置页代码（204 B）。
 * ========================================================================= */
ENTRY(logo_bg_hook)

MEMORY
{
  EXT2 (rx) : ORIGIN = 0x0801E89C, LENGTH = 4
  GFX  (rx) : ORIGIN = 0x0801E8A0, LENGTH = 0x48
  STUB (rx) : ORIGIN = 0x0801E8E8, LENGTH = 0x10
  EXT1 (rx) : ORIGIN = 0x0801E8F8, LENGTH = 8
  HOOK (rx) : ORIGIN = 0x0801E900, LENGTH = 0x634
  TEXT (rx) : ORIGIN = 0x0801EF34, LENGTH = 0xCC
}

SECTIONS
{
  .ext2    : { *(.ext2) } > EXT2
  .gfx     : { *(.gfx) } > GFX
  .stub    : { *(.stub) } > STUB
  .ext1    : { *(.ext1) } > EXT1
  .hook    : {
    KEEP(*(.hook))
    *(.rodata)
    *(.rodata.*)
  } > HOOK
  .settings : {
    KEEP(*(.settings))
    *(.settings.*)
  } > TEXT

  /DISCARD/ : {
    *(.ARM.exidx*)
    *(.ARM.attributes)
    *(.comment)
    *(.note*)
  }
}