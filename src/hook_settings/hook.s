/* ===========================================================================
 * logo_bg_hook  ——  ATK-T90「1.1.0 功能增强版」绘制层钩子（主段）
 *
 * 位置：0x0801E900..0x0801EF33（1,588 B），与 settings.s 的各小段一起链接成
 *       0x0801E89C..0x0801F000 的 1,892 B 补丁页。
 *
 * 开关：EMODE = 0x20000420（RAM 字节，0 = 关 / 3 = 压暗 75%）
 *       - 由设置页「1.开机显示」（items[1]）切换；
 *       - 上电时由 settings.s 的 seed_tramp 从 A0 页尾槽 0x0801FFFC 恢复；
 *       - 0x0801EFFE 的历史档位字节不再使用。
 *       0 → 原样转发，逐条等价官方；3 → 每通道 >>2（压暗 75%）。
 *       （1/2 档的移位代码仍保留在函数里，菜单不提供这两个档位。）
 *
 * 相对 1.1.0 稳定版（v33 hook.s）的改动：
 *   - EMODE 绝对地址 0x0801EFFE → RAM 镜像 EMODE 0x20000420（所有读点统一）；
 *   - px_fg / cfill_px / cfill_ink / ui_box_hook 四个遗留函数（88 B）换成设置页图标
 *     包装器 wrap_icon（设置页 items[1].+0x04 = 1 时走 2bpp 图标解码）；
 *   - blend_rect 原厂转发尾巴改用 ip 跳转，保留第 4 参 h（r3）；
 *   - hline_solid 关闭分支的跳转池字改指 GAP 尾部的原厂琥珀色桩（0x0801E8E9）；
 *   - 原 ui_box_hook 用过的池槽 0x0801EBD0 保留为占位字，维持后续布局不变。
* ========================================================================= */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .section .hook, "ax"

    .equ EMODE,    0x20000420      /* RAM 镜像字节：0=关 3=压暗75%（见 settings.s seed_tramp） */
    .equ BLIT,     0x08011616
    .equ LOGO,     0x0800600C
    .equ PIXEL,    0x08009A39
    .equ FILL,     0x080118D1
    .equ SCROLL,   0x08011541
    .equ WINDOW,   0x20000122
    .equ AREA_MIN, 2000
    .equ UI_BOX_BODY, 0x08010B6F
    .equ READPX,   0x080119ED
    .equ CFILL,    0x08011951

    .global scroll_logo
    .global logo_bg_hook
    .global logo_bg_px
    .global logo_bg_cjk
    .global blit_px
    .global wrap_icon
                
/* ---------------------------------------------------------------------------
 * fill_rect 拦截入口：r0=x r1=y r2=w r3=h，第 5 参 color 在调用者栈顶 [sp]
 * ------------------------------------------------------------------------ */
    .thumb_func
logo_bg_hook:
    push {r4-r11, lr}
    sub  sp, #12                   /* 48 B，color 在 [sp,#48] */
    mov  r4, r0
    mov  r5, r1
    mov  r6, r2
    mov  r7, r3
    ldr  r8, [sp, #48]

    ldr  r0, =EMODE
    ldrb r0, [r0]
    cmp  r0, #0
    beq.w .Lforward

    /* 大面积（整屏 6400 / 色带 3200）→ Logo */
    mul  r0, r6, r7
    ldr  r1, =AREA_MIN
    cmp  r0, r1
    bge  .Llogo

    /* 黑色块 → Logo */
    cmp  r8, #0
    beq  .Llogo

    /* 界面硬色 → Logo（琥珀 / 灰框 / 深蓝 / 暗灰） */
    movw r0, #0xFC63
    cmp  r8, r0
    beq  .Llogo
    movw r0, #0xC638
    cmp  r8, r0
    beq  .Llogo
    movw r0, #0x04DC
    cmp  r8, r0
    beq  .Llogo
    movw r0, #0x2945
    cmp  r8, r0
    beq  .Llogo
    b.w  .Lforward

.Llogo:
    /* 先黑色清底（去掉上一帧文字残留），再按 Logo 重绘该矩形 */
    movs r0, #0
    str  r0, [sp]
    mov  r0, r4
    mov  r1, r5
    mov  r2, r6
    mov  r3, r7
    ldr  r12, =FILL
    nop                            /* 不清整块底色：交给下面的 Logo 游程重绘覆盖 */

    /* 裁剪到 [0,160)x[0,40) */
    mov  r0, r4
    cmp  r0, #0
    bge  .Lx0
    movs r0, #0
.Lx0:
    mov  r1, r5
    cmp  r1, #0
    bge  .Ly0
    movs r1, #0
.Ly0:
    add  r2, r4, r6
    cmp  r2, #160
    ble  .Lx1
    movs r2, #160
.Lx1:
    cmp  r2, #0
    bge  .Lx1b
    movs r2, #0
.Lx1b:
    add  r3, r5, r7
    cmp  r3, #40
    ble  .Ly1
    movs r3, #40
.Ly1:
    cmp  r3, #0
    bge  .Ly1b
    movs r3, #0
.Ly1b:
    cmp  r2, r0
    ble  .Ldone
    cmp  r3, r1
    ble  .Ldone
    bl   draw_logo_rect
    b    .Ldone

.Lforward:
    str  r8, [sp]
    mov  r0, r4
    mov  r1, r5
    mov  r2, r6
    mov  r3, r7
    ldr  r12, =FILL
    blx  r12

.Ldone:
    add  sp, #12
    pop  {r4-r11, pc}

/* ---------------------------------------------------------------------------
 * draw_logo_rect(x0=r0, y0=r1, x1=r2, y1=r3)  按"非黑同色游程"重绘
 * ------------------------------------------------------------------------ */
    .thumb_func
draw_logo_rect:
    push {r4-r11, lr}
    sub  sp, #4
    mov  r11, r0
    mov  r9, r2
    mov  r10, r3
    mov  r5, r1
    movw r4, #0x600C
    movt r4, #0x0800
    add.w r0, r5, r5, lsl #2
    lsl  r0, r0, #6
    add  r4, r4, r0

.Ld_row:
    cmp  r5, r10
    bge  .Ld_done
    mov  r6, r11
.Ld_run:
    cmp  r6, r9
    bge  .Ld_next
    lsl  r0, r6, #1
    ldrh r7, [r4, r0]
    nop                            /* Logo 纯黑像素同样作为游程画下去，保证单遍重绘 */
    add  r8, r6, #1
.Ld_ext:
    cmp  r8, r9
    bge  .Ld_emit
    lsl  r0, r8, #1
    ldrh r0, [r4, r0]
    cmp  r0, r7
    bne  .Ld_emit
    add  r8, r8, #1
    b    .Ld_ext
.Ld_emit:
    ldr  r1, =EMODE
    ldrb r0, [r1]
    cmp  r0, #2
    blo  .Ld_put
    subs r0, r0, #1
    uxth r7, r7
    lsrs r3, r7, #11
    lsr  r3, r3, r0
    lsls r3, r3, #11
    lsrs r12, r7, #5
    movs r1, #0x3F
    ands r12, r1
    lsr  r12, r12, r0
    lsls r12, r12, #5
    orrs r3, r3, r12
    movs r1, #0x1F
    ands r7, r1
    lsr  r7, r7, r0
    orrs r7, r7, r3
.Ld_put:
    sub  r2, r8, r6
    mov  r0, r6
    mov  r1, r5
    movs r3, #1
    sub  sp, #8
    str  r7, [sp]
    ldr  r12, =FILL
    blx  r12
    add  sp, #8
    mov  r6, r8
    b    .Ld_run
.Ld_skip:
    add  r6, r6, #1
    b    .Ld_run
.Ld_next:
    add  r5, r5, #1
    add  r4, r4, #320
    b    .Ld_row
.Ld_done:
    add  sp, #4
    pop  {r4-r11, pc}

/* ---------------------------------------------------------------------------
 * logo_color_xy：r0=x r1=y r2=原底色  →  r2 = 应刷的 Logo 颜色（不碰 r0/r1）
 * ------------------------------------------------------------------------ */
    .thumb_func
logo_color_xy:
    ldr  r3, =EMODE
    ldrb r3, [r3]
    cbz  r3, .Lcy_ret
    cmp  r0, #160
    bhs  .Lcy_ret
    cmp  r1, #40
    bhs  .Lcy_ret
    push {r4, r5, r6, lr}
    mov  r6, r3
    add.w r3, r1, r1, lsl #2
    lsl  r3, r3, #5
    add  r3, r3, r0
    lsls r3, r3, #1
    ldr  r12, =LOGO
    ldrh r2, [r12, r3]
    cmp  r6, #1
    beq  .Lcy_out
    movs r4, #1
    cmp  r6, #2
    beq  .Lcy_dim
    movs r4, #2
.Lcy_dim:
    uxth r2, r2
    lsrs r3, r2, #11
    lsr  r3, r3, r4
    lsls r3, r3, #11
    lsrs r5, r2, #5
    movs r12, #0x3F
    ands r5, r12
    lsr  r5, r5, r4
    lsls r5, r5, #5
    orrs r3, r3, r5
    movs r12, #0x1F
    ands r2, r12
    lsr  r2, r2, r4
    orrs r2, r2, r3
.Lcy_out:
    pop  {r4, r5, r6, pc}
.Lcy_ret:
    bx   lr

/* ---------------------------------------------------------------------------
 * logo_bg_px：ASCII 光栅器底色通道（r0=x r1=y r2=bg）→ 自己调 pixel
 * ------------------------------------------------------------------------ */
    .thumb_func
logo_bg_px:
    push {r4, lr}
    bl   logo_color_xy
    ldr  r3, =PIXEL
    blx  r3
    pop  {r4, pc}

/* ---------------------------------------------------------------------------
 * logo_bg_cjk：汉字光栅器底色通道（x=r6 y=r4）→ 只返回 r2
 * ------------------------------------------------------------------------ */
    .thumb_func
logo_bg_cjk:
    ldr  r3, =EMODE
    ldrb r3, [r3]
    cbz  r3, .Lbk_bg
    cmp  r6, #160
    bhs  .Lbk_bg
    cmp  r4, #40
    bhs  .Lbk_bg
    push {r0, lr}
    mov  r0, r6
    mov  r1, r4
    ldr  r2, [sp, #0x4C]
    bl   logo_color_xy
    pop  {r0, pc}
.Lbk_bg:
    ldr  r2, [sp, #0x44]
    bx   lr

/* ---------------------------------------------------------------------------
 * blit_px：blit16 逐像素（r0=x r1=y r2=源像素），源像素 0 → Logo
 * ------------------------------------------------------------------------ */
    .thumb_func
blit_px:
    push {r4, lr}
    cmp  r2, #0
    bne  .Lbp_out
    bl   logo_color_xy
.Lbp_out:
    ldr  r3, =PIXEL
    blx  r3
    pop  {r4, pc}

/* ---------------------------------------------------------------------------
 * wrap_icon：设置页图标绘制包装（v39 起取代 px_fg / cfill_px / cfill_ink / ui_box_hook
 *   四个 v33 遗留函数，正好占满同一段 88 B：0x0801EB04..0x0801EB5B）
 *   入口 r0=x r1=y r2=w r3=h，[sp]=icon 指针。
 *   [sp]==1 → 本项目 2bpp 图标：逐行解成 16 像素 RGB565 行缓冲，再按 16 行调用原厂 blit；
 *   其它值 → 恢复 r3 后尾部跳到原厂图标 blit 0x08011616，参数/栈不动。
 * ------------------------------------------------------------------------ */
    .global wrap_icon
    .thumb_func
wrap_icon:
    mov   ip, r3                  /* keep h in ip for the stock tail-forward */
    ldr   r3, [sp, #0]            /* icon pointer (caller's 5th-arg slot) */
    cmp   r3, #1                  /* magic: our 2bpp icon */
    beq   .Lown
    mov   r3, ip                  /* restore h */
    b.w   BLIT                    /* stock icon: tail-forward, args/stack untouched */
.Lown:
    push  {r4, r5, r6, r7, lr}
    sub   sp, #48                 /* sp+0 out slot, sp+4..35 row buf, sp+40 x */
    str   r0, [sp, #40]           /* save x */
    mov   r5, r1                  /* y */
    add   r0, sp, #4
    str   r0, [sp]                /* 5th arg for BLIT = row buffer */
    movs  r4, #16                 /* rows */
    ldr   r6, .Lic_src            /* 0x0801EB58: icon_src = 0x0801E8A8 */
    mov   r7, r6
    subs  r7, #8                  /* r7 = icon_pal */
.Lrow:
    ldr   r1, [r6]
    adds  r6, #4
    rev   r1, r1                  /* MSB-first 2bpp stream */
    add   r2, sp, #4
    movs  r3, #16                 /* pixel counter (r3 free until the blit call) */
.Lpix:
    lsrs  r0, r1, #30
    lsls  r1, r1, #2
    lsls  r0, r0, #1
    ldrh  r0, [r7, r0]
    strh  r0, [r2]
    adds  r2, #2
    subs  r3, #1
    bne   .Lpix
    ldr   r0, [sp, #40]           /* x */
    mov   r1, r5                  /* y + i */
    movs  r2, #16
    movs  r3, #1
    bl    BLIT
    adds  r5, #1
    subs  r4, #1
    bne   .Lrow
    add   sp, #48
    pop   {r4, r5, r6, r7, pc}       /* r4..r7 + return address (saved lr) */
    .hword 0                      /* 0x0801EB56: 零填充（与成品一致，不用 NOP） */
.Lic_src:                         /* 0x0801EB58 */
    .word icon_src

/* ---------------------------------------------------------------------------
 * blend_px：单像素 50% 混合（r0=x r1=y r2=底色）→ 输出 ((底色&F7DE)>>1)+((Logo&F7DE)>>1)
 *   logo_color_xy 只写 r2..r6/ip，不动 r0/r1，所以 x/y 在调用后仍然有效。
 * ------------------------------------------------------------------------ */
    .thumb_func
blend_px:
    push {r4, r5, r7, lr}          /* 16 B，栈 8 字节对齐 */
    mov  r7, r2                    /* 保住底色，r7 不被 logo_color_xy 使用 */
    bl   logo_color_xy             /* 返回 r2 = Logo 像素（已按 mode 降位） */
    movw r5, #0xF7DE
    and  r7, r7, r5
    lsrs r7, r7, #1
    and  r2, r2, r5
    lsrs r2, r2, #1
    add  r2, r2, r7                /* 两半相加 = 50% 混合 */
    ldr  r3, =PIXEL
    blx  r3
    pop  {r4, r5, r7, pc}

/* ---------------------------------------------------------------------------
 * blend_rect：矩形填充的"半透明"版（签名同 fill_rect 0x0801187C）
 *   r0=x r1=y r2=w r3=h，调用者栈上 [sp+0]=颜色
 *   EMODE==0 → 原厂 fill_rect；否则逐像素 blend_px。
 *   用于 ui_box 的三条内层矩形包装器（0x08010F26 / 0x08010EDA / 0x08010EFA）。
 * ------------------------------------------------------------------------ */
    .thumb_func
blend_rect:
    push {r4, r5, r6, r7, r8, r9, r10, lr}   /* 32 B，栈 8 字节对齐 */
    ldr  r4, =EMODE
    ldrb r4, [r4]
    cmp  r4, #0
    beq  .Lbr_stock
    ldr  r5, [sp, #32]             /* 颜色：7 个寄存器 + lr 之外的第 8 个槽 */
    mov  r8, r0                    /* x0 */
    add  r9, r0, r2                /* x1 */
    mov  r6, r1                    /* y 当前 */
    add  r7, r1, r3                /* y1 */
.Lbr_y:
    cmp  r6, r7
    bge  .Lbr_done
    mov  r4, r8
.Lbr_x:
    cmp  r4, r9
    bge  .Lbr_ny
    mov  r0, r4
    mov  r1, r6
    mov  r2, r5
    bl   blend_px
    adds r4, r4, #1
    b    .Lbr_x
.Lbr_ny:
    adds r6, r6, #1
    b    .Lbr_y
.Lbr_done:
    pop  {r4, r5, r6, r7, r8, r9, r10, pc}
.Lbr_stock:
    pop  {r4, r5, r6, r7, r8, r9, r10, lr}
    ldr.w ip, =FILL               /* v40: r3 是第 4 参 h，不能被转发目标覆盖 */
    bx   ip

    .ltorg
    .word UI_BOX_BODY             /* v33 遗留池槽（原 ui_box_hook 的字面量），保留以维持后续布局 */

/* ---------------------------------------------------------------------------
 * scroll_logo（v23 省算力版）
 *   第 1 段（|texty| >= h）：只清「这一帧刚空出来的 1 行」再重画旧数字，
 *     不再整条重画 —— 每帧写像素数与原厂滚动例程同量级。
 *   第 2 段（|texty| <  h）：沿用 v18 的整条重画（已上机验证稳定）。
 *   r0=x0 r1=y0 r2=x1 r3=y1；侧信道 r5 = 调用方文字 y 偏移；
 *   [sp+0]=方向（1=加温/内容下移 0=减温/内容上移） [sp+4]=步长 [sp+8]=填充色
 * ------------------------------------------------------------------------ */
    .thumb_func
scroll_logo:
    ldr  r12, =EMODE
    ldrb r12, [r12]
    cmp  r12, #0
    beq  .Lsl_stock

    push {r0-r8, lr}                /* 40 B */
    sub  sp, #24                    /* 合计 64 B，8 字节对齐 */
    mov  r4, r0                     /* x0 */
    mov  r5, r1                     /* y0 */
    mov  r6, r2                     /* x1 */
    mov  r7, r3                     /* y1 */
    ldr  r0, [sp, #44]              /* 侧信道：调用方 r5（文字 y 偏移，有符号）*/
    ldr  r1, [sp, #64]              /* 方向：1=内容下移（加温） 0=内容上移（减温）*/
    str  r1, [sp, #0]
    cmp  r0, #0
    bpl  .Lsl_abs
    rsb  r8, r0, #0                 /* |texty| */
    b    .Lsl_phase
.Lsl_abs:
    mov  r8, r0
.Lsl_phase:
    /* 保存并展开裁剪窗口 */
    ldr  r12, =WINDOW
    ldrh r0, [r12, #4]
    strh r0, [sp, #4]
    ldrh r0, [r12, #6]
    strh r0, [sp, #6]
    ldrh r0, [r12, #8]
    strh r0, [sp, #8]
    ldrh r0, [r12, #10]
    strh r0, [sp, #10]
    movs r0, #0
    strh r0, [r12, #4]
    strh r0, [r12, #6]
    movs r0, #159
    strh r0, [r12, #8]
    movs r0, #39
    strh r0, [r12, #10]

    /* h = y1 - y0；|texty| < h → 第 2 段 */
    sub  r0, r7, r5
    str  r0, [sp, #16]              /* h */
    cmp  r8, r0
    blt  .Lsl_band

    /* ---------------- 第 1 段：旧数字滑出 ---------------- */
    lsls r0, r0, #1                 /* 2h */
    subs r0, r0, r8                 /* k = 2h - |texty|（= 已滚动帧数 f - 1）*/
    str  r0, [sp, #12]
    /* 清掉这一帧刚空出来的那一行：加温 → y0+k；减温 → y1-1-k */
    ldr  r1, [sp, #0]
    cmp  r1, #0
    beq  .Lsl_row_up
    adds r1, r5, r0
    b    .Lsl_row_go
.Lsl_row_up:
    /* 减温：清「旧数字底边的下一行」= y1 - 1 - k。
     * v24 错写成 y1 - k，每帧都少清 1 行，数字最底一行留在带内随数字上爬。 */
    subs r1, r7, r0
    subs r1, r1, #1
    cmp  r1, r5
    bge  .Lsl_row_go
    mov  r1, r5                     /* 已越过带顶（k==h）：这一帧没有新行，重复清首行即可 */
.Lsl_row_go:
    str  r1, [sp, #20]
    sub  sp, #8
    movs r12, #0
    str  r12, [sp]
    mov  r0, r4
    ldr  r1, [sp, #28]              /* 上面存的 row（sp 已减 8）*/
    sub  r2, r6, r4
    adds r2, r2, #1
    movs r3, #1
    bl   logo_bg_hook
    add  sp, #8

    /* 旧数字按 y = y0 + k + 1（减温：y0 - k - 1）重画 */
    movs r1, #41                    /* 三个字符格：41 / 64 / 87 */
    cmp  r4, r1
    beq  .Lsl_cell0
    adds r1, r1, #23
    cmp  r4, r1
    beq  .Lsl_cell1
    adds r1, r1, #23
    cmp  r4, r1
    beq  .Lsl_cell2
    b    .Lsl_restore
.Lsl_cell0:
    movs r2, #0
    b    .Lsl_draw
.Lsl_cell1:
    movs r2, #1
    b    .Lsl_draw
.Lsl_cell2:
    movs r2, #2
.Lsl_draw:
    ldr  r1, =0x0801635C            /* 该池槽存 %3d 缓冲区地址 */
    ldr  r1, [r1]                   /* 0x200002AC：旧数字串 */
    add  r2, r1, r2
    ldr  r0, [sp, #12]              /* k */
    ldr  r1, [sp, #0]               /* 方向 */
    cmp  r1, #0
    beq  .Lsl_up
    add  r1, r5, r0                 /* 加温：y = y0 + k + 1 */
    adds r1, r1, #1
    b    .Lsl_y
.Lsl_up:
    sub  r1, r5, r0                 /* 减温：y = y0 - k - 1 */
    subs r1, r1, #1
.Lsl_y:
    mov  r0, r4
    mov  r3, r5                     /* clip0 = y0 */
    sub  sp, #8
    str  r7, [sp]                   /* clip1 = y1 */
    str  r6, [sp, #4]               /* clipx = x1 */
    bl   draw_digits
    add  sp, #8
    b    .Lsl_restore

    /* ---------------- 第 2 段：新数字滑入 ---------------- */
    /* 只还原「新数字字符格尚未覆盖」的那一段，字符格覆盖区由原厂底色通道画 Logo */
.Lsl_band:
    ldr  r0, [sp, #44]              /* texty（有符号）*/
    ldr  r1, [sp, #0]               /* 方向 */
    cmp  r1, #0
    beq  .Lsl_gap_up
    /* 加温：待还原 [texty+28, y1] */
    ldr  r2, =0x08018CA8            /* 数字描述符 */
    ldrh r2, [r2, #2]               /* 字高 = 28 */
    add  r0, r0, r2
    cmp  r0, r7
    bgt  .Lsl_restore               /* 起点已越过 y1：无需还原 */
    mov  r1, r0                     /* 起点 */
    sub  r3, r7, r0                 /* 高度 - 1 */
    adds r3, r3, #1
    b    .Lsl_gap_go
.Lsl_gap_up:
    /* 减温：待还原 [y0, texty-1] */
    subs r1, r0, #1
    cmp  r1, r5
    blt  .Lsl_restore               /* 终点未进入带内 */
    mov  r0, r5                     /* 起点 */
    sub  r3, r1, r5
    adds r3, r3, #1
    mov  r1, r0
.Lsl_gap_go:
    sub  sp, #8
    movs r12, #0
    str  r12, [sp]
    mov  r0, r4
    sub  r2, r6, r4
    adds r2, r2, #1
    /* r1=起点 y, r3=高度 */
    bl   logo_bg_hook
    add  sp, #8

.Lsl_restore:
    ldr  r12, =WINDOW
    ldrh r0, [sp, #4]
    strh r0, [r12, #4]
    ldrh r0, [sp, #6]
    strh r0, [r12, #6]
    ldrh r0, [sp, #8]
    strh r0, [r12, #8]
    ldrh r0, [sp, #10]
    strh r0, [r12, #10]
    add  sp, #24
    pop  {r0-r8, pc}

.Lsl_stock:
    ldr  r12, =SCROLL
    bx   r12

    .ltorg

/* ---------------------------------------------------------------------------
 * draw_digits：把「旧数字」按任意 y 重画，并裁剪到滚动矩形内
 *   r0=x（字符格左边界） r1=y（字形顶行） r2=str（%3d 缓冲区指针）
 *   r3=clip0（矩形 y0）  [sp+0]=clip1（矩形 y1）  [sp+4]=clipx（矩形 x1）
 *   字体：描述符 0x08018C08（宽 23 / 高 28），字形表 0x080188BF，
 *         每字形 84 B（28 行 × 3 B，MSB 为最左像素），字符表 "0123456789"
 * ------------------------------------------------------------------------ */
    .thumb_func
draw_digits:
    push {r4-r11, lr}
    sub  sp, #20                    /* 36+20 = 56 B，8 字节对齐 */
    mov  r4, r0                     /* 当前字符格 x */
    mov  r5, r1                     /* ytop */
    mov  r6, r2                     /* str */
    mov  r7, r3                     /* clip0 */
    ldr  r8, [sp, #56]              /* clip1 */
    ldr  r9, [sp, #60]              /* clipx */
    movs r0, #0
    str  r0, [sp, #12]              /* 已画字符数 */
.Ldg_char:
    ldr  r0, [sp, #12]
    cmp  r0, #3
    bge  .Ldg_done
    ldrb r0, [r6]
    cmp  r0, #0
    beq  .Ldg_done
    cmp  r0, #32                    /* 空格：只占位不画 */
    beq  .Ldg_adv
    subs r0, r0, #48                /* '0' */
    cmp  r0, #9
    bhi  .Ldg_done
    movs r1, #84
    muls r0, r0, r1
    ldr  r1, =0x0801895F
    add  r0, r0, r1
    str  r0, [sp, #8]               /* 字形指针 */
    movs r10, #0                    /* row */
.Ldg_row:
    add  r1, r5, r10                /* y = ytop + row */
    cmp  r1, r7
    blt  .Ldg_rnext
    cmp  r1, r8
    bgt  .Ldg_rnext
    add  r2, r10, r10, lsl #1       /* row*3 */
    ldr  r3, [sp, #8]
    add  r2, r3, r2
    ldrb r3, [r2]
    lsls r3, r3, #16
    ldrb r12, [r2, #1]
    lsls r12, r12, #8
    orrs r3, r3, r12
    ldrb r12, [r2, #2]
    orrs r3, r3, r12
    lsls r3, r3, #8                 /* bit23 -> bit31，之后逐位移出 */
    str  r3, [sp, #0]
    str  r1, [sp, #4]               /* y */
    movs r11, #0                    /* col */
.Ldg_col:
    cmp  r11, #23
    bge  .Ldg_rnext
    ldr  r3, [sp, #0]
    adds r3, r3, r3                 /* C = 最高位 */
    str  r3, [sp, #0]
    bcc  .Ldg_cnext
    add  r0, r4, r11                /* x */
    cmp  r0, r9
    bgt  .Ldg_cnext
    ldr  r1, [sp, #4]               /* y */
    movw r2, #0xFC63                /* 与原厂数字同色 */
    ldr  r3, =PIXEL
    blx  r3
.Ldg_cnext:
    adds r11, r11, #1
    b    .Ldg_col
.Ldg_rnext:
    adds r10, r10, #1
    cmp  r10, #28
    blt  .Ldg_row
.Ldg_adv:
    adds r4, r4, #23
    adds r6, r6, #1
    ldr  r0, [sp, #12]
    adds r0, r0, #1
    str  r0, [sp, #12]
    b    .Ldg_char
.Ldg_done:
    add  sp, #20
    pop  {r4-r11, pc}

    .ltorg                         /* 固定 draw_digits 的字面量池，让前缀布局稳定不变 */

/* ---------------------------------------------------------------------------
 * cfill_logo：行高亮反显（官方 0x080118FC）的 Logo 感知版
 *   签名同官方：r0=x r1=y r2=w r3=h
 *   调用者栈：[sp+0]=c1（墨色，原 0=黑） [sp+4]=c2（底色 0x4DC） [sp+8]=cmp
 *   官方判据是「像素==cmp → 底色，否则 → 墨色」。在 Logo 底上这个判据失效：
 *   Logo 自身的颜色也"!=cmp"，于是被刷成黑块；Logo 的黑底又会刷成蓝点。
 *   这里改成：像素 == 该点应有的 Logo 颜色 ⇒ 背景，画 c2；否则是文字，画 c1。
 *   EMODE==0 → 原样转发官方例程，逐字节等价。
 * ------------------------------------------------------------------------ */
    .global cfill_logo
    .thumb_func
cfill_logo:
    ldr  r12, =EMODE
    ldrb r12, [r12]
    cmp  r12, #0                   /* 开关关闭 → 原厂，r0-r3 必须一字不动 */
    beq  .Lcg_stock

    push {r4-r11, lr}              /* 36 B */
    sub  sp, #4                    /* 40 B，8 字节对齐 */
    add  r6, r0, r2
    subs r6, r6, #1                /* x1 */
    add  r7, r1, r3
    subs r7, r7, #1                /* y1 */
    mov  r4, r0
    mov  r5, r1
    ldr  r8, [sp, #40]             /* c1 墨色 */
    ldr  r9, [sp, #44]             /* c2 底色 */

    cmp  r4, #0
    bge  .Lcg_c1
    movs r4, #0
.Lcg_c1:
    cmp  r5, #0
    bge  .Lcg_c2
    movs r5, #0
.Lcg_c2:
    cmp  r6, #159
    ble  .Lcg_c3
    movs r6, #159
.Lcg_c3:
    cmp  r7, #39
    ble  .Lcg_c4
    movs r7, #39
.Lcg_c4:
    ldr  r12, =WINDOW
    ldrh r0, [r12, #4]
    cmp  r4, r0
    bge  .Lcg_w2
    mov  r4, r0
.Lcg_w2:
    ldrh r0, [r12, #6]
    cmp  r5, r0
    bge  .Lcg_w3
    mov  r5, r0
.Lcg_w3:
    ldrh r0, [r12, #8]
    cmp  r6, r0
    ble  .Lcg_w4
    mov  r6, r0
.Lcg_w4:
    ldrh r0, [r12, #10]
    cmp  r7, r0
    ble  .Lcg_y0
    mov  r7, r0
.Lcg_y0:
    mov  r10, r5
.Lcg_row:
    cmp  r10, r7
    bgt  .Lcg_done
    mov  r11, r4
.Lcg_col:
    cmp  r11, r6
    bgt  .Lcg_nrow
    mov  r0, r11
    mov  r1, r10
    ldr  r3, =READPX
    blx  r3                        /* r0 = 当前帧缓冲像素（含旋转） */
    str  r0, [sp, #0]
    mov  r0, r11
    mov  r1, r10
    bl   logo_color_xy             /* r2 = 该点应有的 Logo 颜色（已按 mode 降位） */
    ldr  r0, [sp, #0]
    cmp  r0, r2
    beq  .Lcg_bg
    mov  r2, r8                    /* 不是底色 → 文字墨色 */
    cmp  r2, #0                    /* 选中条改成半透明后黑字在暗底上看不清 → 提为白 */
    bne  .Lcg_put
    movw r2, #0xFFFF
.Lcg_put:
    mov  r0, r11
    mov  r1, r10
    ldr  r3, =PIXEL
    blx  r3
    b    .Lcg_next
.Lcg_bg:
    /* 底色不实心填充：50% 底色 + 50% 暗化 Logo 的半透明条 */
    mov  r0, r11
    mov  r1, r10
    mov  r2, r9
    bl   blend_px
.Lcg_next:
    adds r11, r11, #1
    b    .Lcg_col
.Lcg_nrow:
    adds r10, r10, #1
    b    .Lcg_row
.Lcg_done:
    add  sp, #4
    pop  {r4-r11, pc}
.Lcg_stock:
    ldr  r12, =CFILL
    bx   r12

    .ltorg


    .equ HLINE,    0x0801E8E9      /* GAP tail stub: movw r3,#0x4DC ; ldr ip,=0x08010F17 ; bx ip (thumb bit set) */

/* ---------------------------------------------------------------------------
 * hline_solid：1 px 横线（0x08010EC2 签名：x=r0 y=r1 w=r2 color=r3）
 *   设置页"选项下方提示条"专用：不走 blend，直接调用原厂 fill_rect 实心绘制，
 *   并且向上多画一行（h=2），保证在暗 Logo 上看得见。EMODE==0 时原样转发。
 * ------------------------------------------------------------------------ */
    .global hline_solid
    .thumb_func
hline_solid:
    ldr  r12, =EMODE
    ldrb r12, [r12]
    cmp  r12, #0
    beq  .Lhs_stock
    push {r4, lr}
    sub  sp, #8
    str  r3, [sp]                  /* 颜色：原厂 fill_rect 的第 5 参 */
    cmp  r1, #0
    beq  .Lhs_one
    subs r1, r1, #1                /* 上移一行，画 2 行 */
    movs r3, #2
    b    .Lhs_go
.Lhs_one:
    movs r3, #1
.Lhs_go:
    ldr  r12, =FILL
    blx  r12
    add  sp, #8
    pop  {r4, pc}
.Lhs_stock:
    ldr  r12, =HLINE
    bx   r12

    .ltorg
