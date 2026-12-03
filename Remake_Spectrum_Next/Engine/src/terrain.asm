; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; terrain.asm: the level's terrain map (Lnnn.MAP's pages 4-36, a column of
; 160 bytes each, 51 to a page): looking at it, and changing it as the skills
; do, with what changes drawn again on the screen.
;
; A byte is the pixel's colour, as it is in the game's video memory: 8-15 is
; terrain (solid), 0 is air. As there, x past the right edge is the next
; row's left (the game's rows are 208 bytes one after another), and before
; the left edge the row before's right; rows outside the level are air, and
; what's written to them is lost.

; ------------------------------------------------------------------ looking

; A = 8 (and NZ) where the terrain at x = HL, row = DE is solid, 0 (Z)
; where it's air; BC, DE, HL kept
terr_px:
            push hl
            call terr_addr
            jp c, tpx_air
            ld a, (hl)
            and 8
            pop hl
            ret
tpx_air:
            xor a
            pop hl
            ret

; HL = the address of the terrain at x = HL, row = DE, its page in slot 1;
; carry if it's outside the level (A changes, BC and DE kept)
terr_addr:
            push de
            push bc
            bit 7, h                ; x < 0: the row before's right
            jp z, ta_pos
ta_neg:
            ld bc, 1664
            add hl, bc
            dec de
            bit 7, h
            jp nz, ta_neg
ta_pos:
            ld a, h                 ; x >= 1664: the next row's left
            cp 6
            jp c, ta_in
            jp nz, ta_sub
            ld a, l
            cp $80
            jp c, ta_in
ta_sub:
            ld bc, -1664
            add hl, bc
            inc de
            jp ta_pos
ta_in:
            ld a, d                 ; rows outside 0-159: none
            or a
            jp nz, ta_out
            ld a, e
            cp VIEW_H
            jp nc, ta_out
            ld bc, (tp_last)        ; the same column as last time?
            ld a, b
            cp h
            jp nz, ta_col
            ld a, c
            cp l
            jp nz, ta_col
            ld hl, (tp_base)
            ld a, (tp_page)
            jp ta_read
ta_col:
            ld (tp_last), hl
            push de
            ld d, h                 ; q = x / 51: (5x + 5x / 256) / 256 is at most 1 short
            ld e, l
            add hl, hl
            add hl, hl
            add hl, de
            ld c, h
            ld b, 0
            add hl, bc
            ld c, h
            push de
            ld d, c
            ld e, 51
            mul d, e
            pop hl
            or a
            sbc hl, de              ; L = x - 51q
            ld b, 51
ta_fix:
            ld a, l
            cp b
            jp c, ta_r
            sub b
            ld l, a
            inc c
            jp ta_fix
ta_r:
            ld d, l                 ; the column's top: TERR + r * 160, in page MAP_TERR + q
            ld e, 160
            mul d, e
            ld hl, TERR
            add hl, de
            ld (tp_base), hl
            ld a, c
            add a, MAP_TERR
            ld (tp_page), a
            pop de
ta_read:
            push hl
            ld hl, win1
            cp (hl)
            jp z, ta_mapped
            ld (hl), a
            nextreg $51, a
ta_mapped:
            pop hl
            ld c, e
            ld b, 0
            add hl, bc
            pop bc
            pop de
            or a
            ret
ta_out:
            pop bc
            pop de
            scf
            ret

; ------------------------------------------------------------------ changing

; B pixels from x = HL in row DE made air (the digger, 5EBAh): NZ if any of
; them was solid
erase_run:
            ld (ci_x), hl
            ld (ci_row), de
            ld a, 1
            ld (ci_wh), a
            ld a, b
            ld (ci_wh + 1), a
            ld c, 0
er_px:
            push hl
            call terr_addr
            jp c, er_skip
            ld a, (hl)
            or c
            ld c, a
            ld (hl), 0
er_skip:
            pop hl
            inc hl
            djnz er_px
            ld a, c
            and 8
            ld (er_any), a
            call ci_redraw
            ld a, (er_any)
            or a
            ret

; a brick: 6 pixels from x = HL in row DE made solid, colour + 8 (5F0Fh)
brick_run:
            ld (ci_x), hl
            ld (ci_row), de
            ld a, 1
            ld (ci_wh), a
            ld a, 6
            ld (ci_wh + 1), a
            ld b, a
br_px:
            push hl
            call terr_addr
            jp c, br_skip
            ld a, (hl)
            or 8
            ld (hl), a
br_skip:
            pop hl
            inc hl
            djnz br_px
            jp ci_redraw

; mask item A of EXTRA.BIN (its pixels 1 taken away) at x = HL, row = DE
cut_item:
            ld (ci_x), hl
            ld (ci_row), de
            ld l, a
            ld h, 0
            call ext_item           ; DE = its pixels (slots 2-3), B x C
            ld (ci_wh), bc
            ld (ci_src), de
            ld hl, (ci_x)
            ld (ci_cx), hl
ci_col:
            push bc
            ld de, (ci_row)
            ld a, (ci_wh)
            ld b, a
ci_px:
            ld hl, (ci_src)
            ld a, (hl)
            inc hl
            ld (ci_src), hl
            dec a
            jp nz, cit_next
            ld hl, (ci_cx)
            call terr_addr
            jp c, cit_next
            ld (hl), 0
cit_next:
            inc de
            djnz ci_px
            ld hl, (ci_cx)
            inc hl
            ld (ci_cx), hl
            pop bc
            djnz ci_col
            ; on into ci_redraw

; what was changed (ci_x, ci_row, ci_wh) drawn again where it's in the view
ci_redraw:
            ld hl, (ci_x)
            ld de, (ci_row)
            ld bc, (ci_wh)
            ; on into redraw_rect

; the level's x = HL to HL + B - 1, rows DE to DE + C - 1 (signed) drawn
; again where they're in the view
redraw_rect:
            push hl                 ; (the digits and particles taken away first, or what's
            push de                 ; under them would come back over the change)
            push bc
            call ov_restore
            pop bc
            pop de
            pop hl
            ld (rr_x), hl
            ld a, b
            ld (rr_w), a
            push de
            ld l, c                 ; the rows: max(row, 0) to min(row + h, 160)
            ld h, 0
            add hl, de
            ld de, VIEW_H
            call smin
            pop de
            push hl
            ex de, hl
            ld de, 0
            call smax
            ex de, hl               ; DE = the first
            pop hl
            or a
            sbc hl, de
            ret z
            ret m
            ld a, l
            ld (rr_h), a
            ld a, e
            ld (rr_r0), a
            ld hl, (rr_x)           ; the columns: max(x, scroll) to min(x + w, scroll + 320)
            ld de, (scroll)
            call smax
            ld (rr_c0), hl
            ld a, (rr_w)
            ld e, a
            ld d, 0
            ld hl, (rr_x)
            add hl, de
            push hl
            ld hl, (scroll)
            ld de, 320
            add hl, de
            ex de, hl
            pop hl
            call smin
            ld de, (rr_c0)
            or a
            sbc hl, de
            ret z
            ret m
            ex de, hl               ; DE = how many, HL = the first
            ld a, (rr_r0)
            ld b, a
            ld a, (rr_h)
            ld c, a
            push ix
            call rect_draw
            pop ix
            ret

; ------------------------------------------------------------------ the item banks

; item HL of EXTRA.BIN: DE = its pixels at SRC (slots 2-3), B x C
ext_item:
            ld a, EXTRA_PAGE
            jp bank_item
