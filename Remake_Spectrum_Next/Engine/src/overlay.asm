; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; overlay.asm: what the game draws over the level for a tick and then takes
; away: a bomber's countdown digit and an explosion's particles (6E83h),
; drawn into Layer 2 with the pixels under them kept (OV_PAGE, in slots 0-1)
; and put back next tick just before they're drawn again, or before anything
; else is drawn there (a change to the terrain, a scroll), so that they're on
; the screen nearly all the time. And the explosion itself, 32 x 32: four
; sprites.

OV_MAX      EQU 4096                ; pixels (4 bytes each: page, address, the pixel under it)
BOOM_SPR    EQU 80                  ; sprites 80-87: two explosions at once
BOOM_PAT    EQU 120                 ; its 4-bit patterns 120-123

; ------------------------------------------------------------------ the pixels

; the pixels drawn last tick put back as they were (last first)
ov_restore:
            ld hl, (ov_n)
            ld a, h
            or l
            ret z
            call ov_map
            add hl, hl
            add hl, hl
ovr_px:
            dec hl
            ld c, (hl)
            dec hl
            ld d, (hl)
            dec hl
            ld e, (hl)
            dec hl
            ld a, (hl)
            nextreg $57, a
            ld a, c
            ld (de), a
            ld a, h
            or l
            jp nz, ovr_px
            ld (ov_n), hl
            ret

; OV_PAGE in slots 0-1
ov_map:
            ld a, OV_PAGE
            nextreg $50, a
            ld (win0), a
            inc a
            nextreg $51, a
            ld (win1), a
            ret

; colour (ov_c) at Layer 2's column HL (0-319), row E, the pixel under it kept
ov_put:
            ld a, h                 ; its page: L2_PAGE + column / 32
            add a, a
            add a, a
            add a, a
            ld d, a
            ld a, l
            rlca
            rlca
            rlca
            and 7
            or d
            add a, L2_PAGE
            ld b, a
            nextreg $57, a
            ld a, l
            and $1F
            or WINDOW >> 8
            ld h, a
            ld l, e
            push hl
            ld hl, (ov_n)
            ld a, h
            cp OV_MAX >> 8
            jp nc, ovp_full
            inc hl
            ld (ov_n), hl
            dec hl
            add hl, hl
            add hl, hl
            ex de, hl
            pop hl
            ld a, b
            ld (de), a
            inc de
            ld a, l
            ld (de), a
            inc de
            ld a, h
            ld (de), a
            inc de
            ld a, (hl)
            ld (de), a
            ld a, (ov_c)
            ld (hl), a
            ret
ovp_full:
            pop hl
            ret

; colour (ov_c) at the level's (scroll + HL, row DE), if that's in the view
ov_level:
            bit 7, h                ; 0-319
            ret nz
            push hl
            ld bc, -320
            add hl, bc
            pop hl
            ret c
            ld a, d                 ; 0-159
            or a
            ret nz
            ld a, e
            cp VIEW_H
            ret nc
            add a, VIEW_TOP
            ld e, a
            ld bc, (ov_sm)          ; its column: (scroll mod 320 + x) mod 320
            add hl, bc
            push hl
            ld bc, -320
            add hl, bc
            pop bc
            jp c, ov_put
            ld h, b
            ld l, c
            jp ov_put

; ------------------------------------------------------------------ each tick

; every lemming's countdown digit and explosion particles
ov_draw:
            call ov_map
            ld hl, (scroll)
            call mod320
            ld (ov_sm), hl
            ld a, (released)
            or a
            ret z
            ld b, a
            ld ix, lem_tab
ovd_lem:
            push bc
            ld a, (ix + L_GONE)
            inc a
            jp z, ovd_next
            ld a, (ix + L_BOMB)
            or a
            call nz, ov_digit
            bit 1, (ix + L_ST)
            jp z, ovd_next
            ld a, (ix + L_FRAME)
            or a
            call nz, ov_particles
ovd_next:
            ld de, LREC
            add ix, de
            pop bc
            djnz ovd_lem
            ret

; the countdown: (bomb / 16) + 1, colour 3, 8 rows above the frame and 8
; pixels on from it (706Fh)
ov_digit:
            rrca
            rrca
            rrca
            rrca
            and 15
            inc a
            ld hl, ext_bomb
            add a, (hl)
            ld l, a
            ld h, 0
            call ext_item           ; DE = its pixels (8 x 8, 1 where set)
            ld (ovd_src), de
            ld l, (ix + L_X)        ; x + ox + 8 - scroll
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            ld de, 8
            add hl, de
            ld de, (scroll)
            or a
            sbc hl, de
            ld (ovd_x), hl
            ld l, (ix + L_Y)        ; max(y + oy, 0) - 24
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            bit 7, h
            jp z, ovdg_y
            ld hl, 0
ovdg_y:
            ld de, -24
            add hl, de
            ld (ovd_y), hl
            ld a, 3
            ld (ov_c), a
            ld b, 8
ovdg_col:
            push bc
            ld de, (ovd_y)
            ld b, 8
ovdg_px:
            push bc
            push de
            ld hl, (ovd_src)
            ld a, (hl)
            inc hl
            ld (ovd_src), hl
            cp 1
            jp nz, ovdg_skip
            ld hl, (ovd_x)
            call ov_level
ovdg_skip:
            pop de
            inc de
            pop bc
            djnz ovdg_px
            ld hl, (ovd_x)
            inc hl
            ld (ovd_x), hl
            pop bc
            djnz ovdg_col
            ret

; the explosion's particles: its frame's 80 (dx, dy) from (x - scroll,
; y - 16), particle k in colour colours[(80 - k) & 15] (6E83h)
ov_particles:
            dec a
            ld hl, ext_parts
            add a, (hl)
            ld l, a
            ld h, 0
            call ext_item           ; DE = 160 bytes
            ld (ovd_src), de
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld de, (scroll)
            or a
            sbc hl, de
            ld (ovd_x), hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -16
            add hl, de
            ld (ovd_y), hl
            ld b, 80
ovp_k:
            push bc
            ld hl, (ovd_src)
            ld a, (hl)              ; dx (80h: none)
            inc hl
            ld c, (hl)              ; dy
            inc hl
            ld (ovd_src), hl
            cp $80
            jp z, ovp_next
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            ld hl, (ovd_x)
            add hl, de
            push hl
            ld a, c
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            ld hl, (ovd_y)
            add hl, de
            ex de, hl
            ld a, b                 ; its colour: k = 80 - B, (80 - k) & 15 = B & 15
            and 15
            ld c, a
            ld b, 0
            ld hl, ov_cols
            add hl, bc
            ld a, (hl)
            ld (ov_c), a
            pop hl
            call ov_level
ovp_next:
            pop bc
            djnz ovp_k
            ret

; ------------------------------------------------------------------ the explosion's sprites

; the explosion's frame (LEMMINGS.BIN's item 336, 32 x 32) as 4 patterns
; (left top, right top, left bottom, right bottom), from LEM_PAGE
boom_patterns:
            ld b, 0
bp_quad:
            push bc
            ld hl, A_EXPLODE
            call lem_item           ; DE = its pixels, 32 a column
            pop bc
            push bc
            ld a, b                 ; its first column: (q & 1) * 16, row (q >> 1) * 16
            and 1
            jp z, bp_c
            ld hl, 16 * 32
            add hl, de
            ex de, hl
bp_c:
            ld a, b
            and 2
            jp z, bp_r
            ld hl, 16
            add hl, de
            ex de, hl
bp_r:
            ld a, BOOM_PAT          ; the pattern: (n / 2) | (n odd: 80h)
            add a, b
            srl a
            jp nc, bp_even
            or $80
bp_even:
            push bc
            ld bc, SPR_SLOT
            out (c), a
            pop bc
            ld b, 16                ; 16 rows of 8 pairs
bp_row:
            push bc
            push de
            ld b, 8
bp_pair:
            ld a, (de)
            call nibble
            rlca
            rlca
            rlca
            rlca
            ld c, a
            ld hl, 32
            add hl, de
            ld a, (hl)
            call nibble
            or c
            push bc
            ld bc, SPR_PAT
            out (c), a
            pop bc
            ld hl, 64
            add hl, de
            ex de, hl
            djnz bp_pair
            pop de
            inc de
            pop bc
            djnz bp_row
            pop bc
            inc b
            ld a, b
            cp 4
            jp nz, bp_quad
            ret

; the explosion's 4 sprites (BOOM_SPR + 4 * boom_n) for the lemming IX,
; its frame at (x - 16 - scroll, y - 41), as much as fits
boom_show:
            ld a, (boom_n)
            cp 2
            ret nc
            inc a
            ld (boom_n), a
            dec a
            add a, a
            add a, a
            add a, BOOM_SPR
            ld (bs_spr), a
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld de, -16
            add hl, de
            ld de, (scroll)
            or a
            sbc hl, de
            ld (bs_x), hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, VIEW_TOP - 41
            add hl, de
            ld (bs_y), hl
            ld b, 0
bs_quad:
            ld a, b
            ld (bs_q), a
            ld hl, (bs_x)           ; this one's x, y
            and 1
            jp z, bs_qx
            ld de, 16
            add hl, de
bs_qx:
            ld (bs_qx_), hl
            ld hl, (bs_y)
            ld a, (bs_q)
            and 2
            jp z, bs_qy
            ld de, 16
            add hl, de
bs_qy:
            ld (bs_qy_), hl
            ld a, (bs_spr)
            ld hl, bs_q
            add a, (hl)
            ld bc, SPR_SLOT
            out (c), a
            ld c, SPR_ATTR
            ld hl, (bs_qx_)         ; off the screen to the left or right, or out of the view's rows: hidden
            bit 7, h
            jp z, bs_xr
            ld de, 16
            push hl
            add hl, de
            bit 7, h
            pop hl
            jp nz, bs_hide
            jp bs_xin
bs_xr:
            ld de, -320
            push hl
            add hl, de
            pop hl
            jp c, bs_hide
bs_xin:
            ld de, (bs_qy_)
            ld a, d
            or a
            jp nz, bs_hide
            ld a, e
            cp VIEW_TOP - 15
            jp c, bs_hide
            cp VIEW_TOP + VIEW_H
            jp nc, bs_hide
            out (c), l              ; x
            out (c), e              ; y
            ld a, h
            and 1
            out (c), a
            ld a, (bs_q)
            add a, BOOM_PAT
            ld e, a
            srl a
            or $C0
            out (c), a
            ld a, e
            and 1
            rrca
            rrca
            or $80
            out (c), a
            jp bs_qnext
bs_hide:
            xor a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
bs_qnext:
            ld a, (bs_q)
            inc a
            ld b, a
            cp 4
            jp nz, bs_quad
            ret

; the explosions' sprites hidden (before sprites_update shows this tick's)
boom_hide:
            xor a
            ld (boom_n), a
            ld bc, SPR_SLOT
            ld a, BOOM_SPR
            out (c), a
            ld c, SPR_ATTR
            ld b, 8
bh_spr:
            xor a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
            djnz bh_spr
            ret
