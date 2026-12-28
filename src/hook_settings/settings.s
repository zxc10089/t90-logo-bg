/* ===========================================================================
 * ATK-T90 设置页「1.开机显示」+ 背景状态持久化
 *
 * 本文件只含 v37 起新增的部分，与 hook.s（0x0801E900..0x0801EF33）一起链接：
 *   0x0801E89C   4 B   a0wrap 返回桩：A0 擦页包装结束后回到原厂 0x08010624
 *   0x0801E8A0  72 B   设置行图标：调色板 8 B + 2bpp 位图 64 B
 *   0x0801E8E8  16 B   hline 原厂琥珀色桩（关闭背景时提示条用回 0x4DC）
 *   0x0801E8F8   8 B   a0wrap 续段：擦页后按 EMODE 回写 SLOT
 *   0x0801EF34 204 B   .settings：标签/插项/切换/启动 seed/A0 擦页包装/池
 *
 * 地址均对应官方 1.1.7（2026-11-30，载荷 104,604 B）。
 * ========================================================================= */
    .syntax unified
    .cpu cortex-m3
    .thumb

    .equ NEW,      0x200046B8
    .equ LANGP,    0x2000002C
    .equ EMODE,    0x20000420
    .equ SLOT,     0x0801FFFC
    .equ INIT,     0x08012160
    .equ LABELFN,  0x0800CE1C
    .equ FLASHWR,  0x08010658
    .equ A0ERASE,  0x08009590
    .equ A0PROG,   0x08009648
    .equ a0wrapE1, 0x0801E8F8
    .equ a0wrap_exit, 0x0801E89C
    .equ HLINE,    0x08010F17

/* --- 0x0801E89C (4 B): a0wrap 失败/完成后的公共出口，回到原厂写块流程 --- */
    .section .ext2, "ax"
    b.w   0x08010624

/* --- 0x0801E8A0 (72 B): 图标调色板 + 2bpp 位图（16x16，MSB 在前） --- */
    .section .gfx, "a"
    .align 2
    .global icon_pal, icon_src
icon_pal:
    .hword 0x0000, 0xFC63, 0xC638, 0x8410
icon_src:
    .incbin "icon_bg_2bpp.bin"

/* --- 0x0801E8E8 (16 B): hline_solid 关闭背景时改回原厂琥珀色 0x4DC ---
 *   pool 字 0x0801EF30 指向这里（带 thumb 位 0x0801E8E9），入口 movw r3 覆盖
 *   调用方为开启背景改过的 0xFC63，再跳到原厂 hline 0x08010F17。 */
    .section .stub, "ax"
    .align 2
    .thumb_func
hline_stock_stub:
    movw  r3, #0x4DC
    ldr   ip, =HLINE
    bx    ip
    .pool

/* --- 0x0801E8F8 (8 B): a0wrap 续段，编程 SLOT 后跳到 ext2 回原厂 --- */
    .section .ext1, "ax"
    bl    0x08009648
    b.n   0x0801E89C
    nop

/* --- 0x0801EF34 (204 B): 设置页逻辑 --- */
    .section .settings, "ax"
    .align 2
    .global bg_label
    .thumb_func
bg_label:
    ldr   r0, =LANGP
    ldr   r0, [r0]
    ldrb  r0, [r0, #4]
    adr   r1, bg_lbls
    ldrb  r0, [r1, r0]
    add   r0, r0, r1
    bx    lr

    .global init_hook
    .thumb_func
init_hook:
    push  {r4, r5, r6, r7, lr}
    bl    INIT
    /* shift items[0..16] upward one 24 B slot, descending. */
    ldr   r4, =NEW
    add.w r5, r4, #(16*24)
1:  ldmia r5!, {r0, r1, r2, r3, r6, r7}
    stmia r5!, {r0, r1, r2, r3, r6, r7}
    subs  r5, #72
    cmp   r5, r4
    bge   1b
    /* after the final iteration r2/r6/r7 = stock item0 fields 2/4/5 = 0 */
    bl    bg_label
    adds  r4, #24
    movs  r1, #1
    ldr   r3, =toggle
    stmia r4!, {r0, r1, r2, r3, r6, r7}
    pop   {r4, r5, r6, r7, pc}

    .global label_hook
    .thumb_func
label_hook:
    push  {r4, r5, lr}
    bl    LABELFN
    ldr   r4, =NEW
    add.w r5, r4, #(16*24)
1:  ldr   r0, [r5]
    str   r0, [r5, #24]
    subs  r5, #24
    cmp   r5, r4
    bge   1b
    bl    bg_label
    str   r0, [r4, #24]
    pop   {r4, r5, pc}

    .global toggle
    .thumb_func
toggle:
    cbnz  r0, 1f
    ldr   r1, =EMODE              /* r1 = &EMODE word = FLASHWR src */
    ldrb  r2, [r1]
    movs  r3, #3
    eors  r2, r3                  /* 0<->3 */
    str   r2, [r1]                /* 32-bit word store: low byte 0/3, upper 0 */
    ldr   r0, =SLOT               /* 0x0801FFFC (A0 page spare word) */
    movs  r2, #1                  /* 1 word */
    b.w   FLASHWR                 /* tail-call stock RMW writer, lr untouched */
1:  bx    lr

    .global a0wrap
    .thumb_func
a0wrap:
    /* stock A0 append calls this in place of BL 0x08009590 with r0=page base.
       erase page, then restore SLOT from EMODE so empty-page / full-wrap
       erase can never drop the background switch state. */
    bl    A0ERASE
    cmp   r0, #6
    beq.n a0wrap_ok
    b.n   a0wrap_exit             /* erase failed: return status != 6 */
a0wrap_ok:
    b.n   a0wrapU

    .global seed_tramp
    .thumb_func
seed_tramp:
    movs  r3, #0
1:  stm   r1!, {r3}
    subs  r2, #4
    bne   1b
    ldr   r2, =SLOT               /* word @0x0801FFFC: 0=off, 3/FF/other=on */
    ldr   r2, [r2]
    cmp   r2, #0
    beq   2f
    movs  r2, #3
2:  ldr   r3, =EMODE
    strb  r2, [r3]
    movs  r2, #0
    bx    lr

    .global a0wrapU
    .thumb_func
a0wrapU:
    ldr   r0, =SLOT
    ldr   r1, =EMODE              /* EMODE byte 0/3 -> word value */
    ldrb  r1, [r1]
    b.n   a0wrapE1

bg_lbls:
    .byte bg_zh - bg_lbls, bg_en - bg_lbls, bg_zh - bg_lbls, bg_zh - bg_lbls, bg_ru - bg_lbls
bg_zh: .asciz "1.开机显示"
bg_en: .asciz "1.BG"
bg_ru: .asciz "1.Фон"

    .balign 4
    .pool
