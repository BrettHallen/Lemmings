; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; view.asm: what's on the screen.
;
; Layer 2 (320x256, a column at a time: column c is in page L2_PAGE + c / 32,
; at E000h + (c & 31) * 256 + row through slot 7). Rows 28-187 are the view of
; the level, a ring of columns: the level's x is in column x mod 320, and
; Layer 2's X offset (NextReg 16h, 71h) is the scroll mod 320, so scrolling
; draws only the columns that come into view. The copper sets the offset to 0
; for the panel's rows (188-227) and back after them, so the panel stays.
;
; The objects are drawn into Layer 2 over the terrain, as the game draws them
; on its screen each frame, in order, by its rules (graphics_formats.md
; section 9); when one moves to another frame, the columns under it are
; drawn again. The lemmings and the cursor are hardware sprites: 4-bit 16x16
; patterns, one for each lemming (pattern n for lemming n), refreshed as its
; frame changes, the rows outside the view left empty.

SCROLL_MIN  EQU 16
SCROLL_MAX  EQU 1280
CURSOR_SPR  EQU 127

; ------------------------------------------------------------------ Layer 2

; HL = column c (0-319): its page in slot 7, HL = its top (A changes)
l2_col:
            ld a, h
            add a, a
            add a, a
            add a, a
            ld h, a
            ld a, l
            rlca
            rlca
            rlca
            and $07
            or h
            add a, L2_PAGE
            nextreg $57, a
            ld a, l
            and $1F
            or WINDOW >> 8
            ld h, a
            ld l, 0
            ret

; HL = x, DE = width, B = y, C = height, A = the colour
fill_rect:
            ld (fr_c), a
            ld a, c
            or a
            ret z
fr_col:
            ld a, d
            or e
            ret z
            push hl
            push de
            push bc
            call l2_col
            ld l, b
            ld a, (fr_c)
fr_px:
            ld (hl), a
            inc l
            dec c
            jp nz, fr_px
            pop bc
            pop de
            pop hl
            inc hl
            dec de
            jp fr_col

; all of Layer 2 in the background colour
cls:
            ld b, 10
            ld a, L2_PAGE
cls_page:
            push bc
            push af
            nextreg $57, a
            ld hl, WINDOW
            ld de, WINDOW + 1
            ld bc, $1FFF
            ld (hl), 0
            ldir
            pop af
            inc a
            pop bc
            djnz cls_page
            ret

; ------------------------------------------------------------------ the palettes

; Layer 2's and the sprites' first 16 from level_pal (Next 9-bit), the engine's own at F0h
set_palettes:
            nextreg $43, $10        ; Layer 2's first palette
            nextreg $40, 0
            ld hl, level_pal
            ld b, 32
sp_l2:
            ld a, (hl)
            nextreg $44, a
            inc hl
            djnz sp_l2
            nextreg $40, $F0
            ld hl, ui_cols
            ld b, 8
sp_ui:
            ld a, (hl)
            nextreg $44, a
            inc hl
            djnz sp_ui
            nextreg $43, $20        ; the sprites' first palette
            nextreg $40, 0
            ld hl, level_pal
            ld b, 32
sp_spr:
            ld a, (hl)
            nextreg $44, a
            inc hl
            djnz sp_spr
            ld c, $E3               ; Layer 2's see-through colour: one it doesn't use
sp_tr:
            ld hl, level_pal
            ld b, 16
            call sp_uses
            jp z, sp_next
            ld hl, ui_cols
            ld b, 4
            call sp_uses
            jp z, sp_next
            ld a, c
            nextreg $14, a
            ret
sp_next:
            inc c
            jp sp_tr

; Z if one of the B colours at HL (two bytes each) is C (its RRRGGGBB)
sp_uses:
            ld a, (hl)
            cp c
            ret z
            inc hl
            inc hl
            djnz sp_uses
            or 1                    ; (NZ)
            ret

ui_cols:    db $02, 0               ; F0h: the background, dark blue
            db $B6, 1               ; F1h: the text, light grey
            db $FC, 0               ; F2h: yellow
            db $6D, 1               ; F3h: grey

; ------------------------------------------------------------------ the view

; the whole view from scroll, the copper and the sprites set
view_full:
            ld hl, (scroll)
            ld de, 320
            ld bc, VIEW_H
            call rect_draw
            ld ix, obj_tab          ; every object as it's drawn now
            ld b, 32
vf_obj:
            ld a, (ix + O_SHOW)
            ld (ix + O_SHOWN), a
            ld de, OBJ
            add ix, de
            djnz vf_obj
            jp copper_scroll

; scroll to HL (16-1280), drawing the columns that come into view
view_scroll:
            ld de, (scroll)
            ld (scroll), hl
            or a
            sbc hl, de              ; HL = how far
            ret z
            push hl                 ; (the digits and particles taken away first: they're where they were)
            call ov_restore
            pop hl
            bit 7, h
            jp nz, vs_left
            push hl
            ld de, 320
            or a
            sbc hl, de
            pop de                  ; DE = n
            jp nc, view_full        ; (a screen or more: all of it)
            ld hl, (scroll)         ; the columns scroll + 320 - n ... scroll + 319
            ld bc, 320
            add hl, bc
            or a
            sbc hl, de
            jp vs_draw
vs_left:
            ex de, hl
            ld hl, 0
            or a
            sbc hl, de              ; HL = n
            push hl
            ld de, 320
            or a
            sbc hl, de
            pop de
            jp nc, view_full
            ld hl, (scroll)         ; the columns scroll ... scroll + n - 1
vs_draw:                            ; HL = the first column, DE = how many
            push hl                 ; the copper's offset first: it takes it after the
            push de                 ; panel (row 228), and the view isn't shown again until
            call copper_scroll      ; the next frame, by when the columns are drawn
            pop de                  ; (below_view)
            pop hl
            ld bc, VIEW_H
            jp rect_draw

; the objects that have moved to another frame: their columns again
objects_redraw:
            ld ix, obj_tab
            ld b, 32
or_loop:
            push bc
            ld a, (ix + O_TYPE)
            cp $FF
            jp z, or_next
            ld a, (ix + O_SHOW)
            cp (ix + O_SHOWN)
            jp z, or_next
            ld (ix + O_SHOWN), a
            call obj_rows           ; B = the first row, C = how many (0: none)
            ld a, c
            or a
            jp z, or_next
            ld (or_rows), bc
            ld l, (ix + O_X)        ; its columns in the view: max(x, scroll) ...
            ld h, (ix + O_X + 1)
            ld de, (scroll)
            call smax
            ld (or_x), hl
            ld l, (ix + O_X)        ; ... to min(x + w, scroll + 320)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_W)
            ld d, 0
            add hl, de
            push hl
            ld hl, (scroll)
            ld de, 320
            add hl, de
            ex de, hl
            pop hl
            call smin
            ld de, (or_x)
            or a
            sbc hl, de              ; how many
            jp z, or_next
            jp m, or_next
            ex de, hl               ; DE = how many, HL = the first
            push ix
            ld bc, (or_rows)
            call rect_draw
            pop ix
or_next:
            ld de, OBJ
            add ix, de
            pop bc
            djnz or_loop
            ret

; the object IX's rows in the level: B = the first, C = how many (0: none)
obj_rows:
            ld l, (ix + O_Y)        ; max(y, 0)
            ld h, (ix + O_Y + 1)
            ld e, (ix + O_H)
            ld d, 0
            add hl, de              ; HL = y + h: min(that, 160)
            ld de, VIEW_H
            call smin
            push hl
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld de, 0
            call smax
            ex de, hl               ; DE = the first row
            pop hl
            or a
            sbc hl, de
            ld c, 0
            ret z
            ret m
            ld c, l
            ld b, e
            ret

; ------------------------------------------------------------------ a column

; the level's columns HL to HL + DE - 1 (all in the view), rows B to
; B + C - 1 (C > 0): the terrain, then the objects over it in order. Up to 32
; columns at a time are put together in SCRATCH (in slot 0, laid out as a
; Layer 2 page) and then copied to Layer 2, so that each pixel on the screen
; is written once, as it ends up: drawn on the screen itself, the terrain
; showed alone under an object until the object was drawn again over it, and
; the beam caught that (the exit's top flickered)
rect_draw:
            ld (rd_end), hl
            ld (rd_left), de
            ld (rd_rows), bc
            ld a, SCRATCH
            nextreg $50, a
            ld (win0), a
rd_chunk:
            ld hl, (rd_left)        ; n = min(what's left, 32)
            ld de, 32
            call smin
            ld (rd_w), hl
            ex de, hl
            ld hl, (rd_left)
            or a
            sbc hl, de
            ld (rd_left), hl
            ld hl, (rd_end)
            ld (rd_x), hl
            ld (rd_cx), hl
            add hl, de
            ld (rd_end), hl
rd_terr:                            ; the terrain into SCRATCH
            push de
            ld hl, (rd_cx)
            call terr_col           ; the terrain's column (slot 1)
            ld a, (rd_rows + 1)
            ld e, a
            ld d, 0
            add hl, de
            push hl
            ld hl, (rd_cx)
            call col_addr           ; DE = SCRATCH's (slot 0)
            pop hl
            ld a, (rd_rows)
            ld c, a
            ld b, 0
            ldir
            ld hl, (rd_cx)
            inc hl
            ld (rd_cx), hl
            pop de
            dec de
            ld a, d
            or e
            jp nz, rd_terr
            ld ix, obj_tab          ; the objects in it, in order
            ld b, 32
rd_obj:
            push bc
            ld a, (ix + O_TYPE)
            cp $FF
            call nz, obj_rect
            ld de, OBJ
            add ix, de
            pop bc
            djnz rd_obj
            ld hl, (rd_x)           ; then SCRATCH to Layer 2, a column at a time
            ld (rd_cx), hl
            ld de, (rd_w)
rd_copy:
            push de
            ld hl, (rd_cx)
            call col_addr
            push de
            ld hl, (rd_cx)
            call mod320
            call l2_col             ; (slot 7)
            ld a, (rd_rows + 1)
            add a, VIEW_TOP
            ld l, a
            ex de, hl
            pop hl
            ld a, (rd_rows)
            ld c, a
            ld b, 0
            ldir
            ld hl, (rd_cx)
            inc hl
            ld (rd_cx), hl
            pop de
            dec de
            ld a, d
            or e
            jp nz, rd_copy
            ld hl, (rd_left)
            ld a, h
            or l
            jp nz, rd_chunk
            ret

; level column HL (rd_x to rd_x + 31): its column in SCRATCH (slot 0) at
; rd_rows' first row, in DE
col_addr:
            ld de, (rd_x)
            or a
            sbc hl, de
            ld d, l
            ld a, (rd_rows + 1)
            add a, VIEW_TOP
            ld e, a
            ret

; the object IX where it's in the rectangle rd_x, rd_w, rd_rows
obj_rect:
            ld l, (ix + O_X)        ; its columns: max(x, rd_x) ...
            ld h, (ix + O_X + 1)
            ld de, (rd_x)
            call smax
            ld (ob_x0), hl
            ld l, (ix + O_X)        ; ... to min(x + w, rd_x + rd_w)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_W)
            ld d, 0
            add hl, de
            push hl
            ld hl, (rd_x)
            ld de, (rd_w)
            add hl, de
            ex de, hl
            pop hl
            call smin
            ld de, (ob_x0)
            or a
            sbc hl, de
            ret z
            ret m
            ld (ob_n), hl
            ld a, (rd_rows + 1)     ; its rows: j = r0 - y, the object's first row here
            ld l, a
            ld h, 0
            ld e, (ix + O_Y)
            ld d, (ix + O_Y + 1)
            or a
            sbc hl, de
            ld b, 0                 ; B = the first j, C = how many, E = the rows skipped in Layer 2
            ld e, 0
            ld a, (rd_rows)
            ld c, a
            bit 7, h
            jp z, ob_jpos
            ld a, h                 ; j < 0: from j = 0, -j rows down
            inc a
            ret nz
            ld a, l
            add a, c
            ret nc
            ret z
            ld c, a
            ld a, l
            neg
            ld e, a
            jp ob_clip
ob_jpos:
            ld a, h                 ; j >= h: none
            or a
            ret nz
            ld a, l
            cp (ix + O_H)
            ret nc
            ld b, l
ob_clip:
            ld a, e
            ld (ob_skip), a
            ld a, (ix + O_H)        ; n = min(n, h - j)
            sub b
            cp c
            jp nc, ob_rows
            ld c, a
ob_rows:
            ld a, c
            or a
            ret z
            ld (ob_rows_n), a
            bit 0, (ix + O_DRAW)    ; upside down: from row h - 1 - j, going up
            jp z, ob_first
            ld a, (ix + O_H)
            dec a
            sub b
            ld b, a
ob_first:
            ld a, b
            ld (ob_j), a
            ld l, (ix + O_ITEM)     ; its frame's pixels
            ld h, (ix + O_ITEM + 1)
            ld e, (ix + O_SHOW)
            ld d, 0
            add hl, de
            call style_item         ; DE = its pixels, C = its height
            ld hl, (ob_x0)          ; + (x0 - its x) * height + j
            push de
            ld e, (ix + O_X)
            ld d, (ix + O_X + 1)
            or a
            sbc hl, de
            ld d, l
            ld e, c
            mul d, e
            pop hl
            add hl, de
            ld a, (ob_j)
            ld e, a
            ld d, 0
            add hl, de
            ld (ob_src), hl
            ld a, c
            ld (ob_h), a
ob_col:
            ld hl, (ob_x0)          ; Layer 2's column
            call col_addr
            ld a, (ob_skip)
            add a, e
            ld e, a
            ex de, hl               ; HL = Layer 2, DE = the pixels
            ld de, (ob_src)
            ld a, (ob_rows_n)
            ld b, a
            ld a, (ix + O_DRAW)
            bit 0, a
            jp nz, ob_flip
            bit 2, a
            jp nz, ob_terr
            bit 1, a
            jp nz, ob_behind
ob_plain:                           ; over everything, see-through FFh
            ld a, (de)
            inc de
            cp $FF
            jp z, ob_p1
            ld (hl), a
ob_p1:
            inc l
            djnz ob_plain
            jp ob_next
ob_behind:                          ; where there's no terrain, see-through as 0
            ld a, (de)
            inc de
            bit 3, (hl)
            jp nz, ob_b1
            cp $FF
            jp nz, ob_b0
            xor a
ob_b0:
            ld (hl), a
ob_b1:
            inc l
            djnz ob_behind
            jp ob_next
ob_terr:                            ; only on terrain, in colour 4 (5 where its own is odd)
            ld a, (de)
            inc de
            bit 3, (hl)
            jp z, ob_t1
            cp $FF
            jp z, ob_t1
            and 1
            or 4
            ld (hl), a
ob_t1:
            inc l
            djnz ob_terr
            jp ob_next
ob_flip:                            ; upside down: the same, going up its column
            ld c, a
ob_f:
            ld a, (de)
            dec de
            cp $FF
            jp nz, ob_f_px
            bit 1, c                ; (see-through: "behind" puts 0 where there's no terrain)
            jp z, ob_f1
            bit 2, c
            jp nz, ob_f1
            bit 3, (hl)
            jp nz, ob_f1
            xor a
            ld (hl), a
            jp ob_f1
ob_f_px:
            bit 2, c
            jp nz, ob_f_terr
            bit 1, c
            jp z, ob_f_put
            bit 3, (hl)
            jp nz, ob_f1
            jp ob_f_put
ob_f_terr:
            bit 3, (hl)
            jp z, ob_f1
            and 1
            or 4
ob_f_put:
            ld (hl), a
ob_f1:
            inc l
            djnz ob_f
ob_next:
            ld hl, (ob_src)         ; the next column
            ld a, (ob_h)
            ld e, a
            ld d, 0
            add hl, de
            ld (ob_src), hl
            ld hl, (ob_x0)
            inc hl
            ld (ob_x0), hl
            ld hl, (ob_n)
            dec hl
            ld (ob_n), hl
            ld a, h
            or l
            jp nz, ob_col
            ret

; HL = the terrain map's column HL (0-1663) at TERR, its page in slot 1
terr_col:
            ld d, h                 ; q = x / 51 (see terr_px)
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
            sbc hl, de
            ld b, 51
tc_fix:
            ld a, l
            cp b
            jp c, tc_r
            sub b
            ld l, a
            inc c
            jp tc_fix
tc_r:
            ld a, c
            add a, MAP_TERR
            nextreg $51, a
            ld (win1), a
            ld d, l
            ld e, 160
            mul d, e
            ld hl, TERR
            add hl, de
            ret

; HL = HL mod 320 (HL 0-1663)
mod320:
            ld de, -320
m3_loop:
            add hl, de
            jp c, m3_loop
            ld de, 320
            add hl, de
            ret

; ------------------------------------------------------------------ the copper

; the copper's list: the X offset 0 for the panel's rows, the scroll's after
copper_init:
            nextreg $62, 0          ; stopped, at 0
            nextreg $61, 0
            ld hl, copper_list
            ld b, copper_end - copper_list
ci_byte:
            ld a, (hl)
            nextreg $60, a
            inc hl
            djnz ci_byte
            nextreg $61, 0
            nextreg $62, $C0        ; from the top of each frame
            ret

copper_list:
            ; (the hardware takes Layer 2's offset for a line before the line
            ; starts: a change at the start of a line is seen on the next. So
            ; each WAIT is for the line before, at its end, past the right
            ; border: COP_H, in 8-pixel steps)
            db $80 | (COP_H << 1), PANEL_TOP - COP_LINE - 1       ; WAIT for the end of the line before the panel's first row
            db $16, 0                               ; X offset 0
            db $71, 0
            db $80 | (COP_H << 1), PANEL_TOP + 40 - COP_LINE - 1  ; WAIT for the end of its last row
cop_lo:     db $16, 0                               ; X offset = the scroll mod 320
cop_hi:     db $71, 0
            db $FF, $FF                             ; HALT
copper_end:

; the copper's offset from scroll
copper_scroll:
            ld hl, (scroll)
            call mod320
            nextreg $61, cop_lo + 1 - copper_list
            nextreg $62, $C0
            ld a, l
            nextreg $60, a
            nextreg $61, cop_hi + 1 - copper_list
            nextreg $62, $C0
            ld a, h
            nextreg $60, a
            ret

; ------------------------------------------------------------------ the sprites

; the lemmings' 336 frames (16 wide) as 4-bit 16x16 patterns, from
; LEMMINGS.BIN (read into LEM_PAGE): 128 bytes each, 64 to a page from PAT_PAGE
make_patterns:
            ld hl, 0
mp_item:
            push hl
            call lem_item           ; DE = its pixels, B x C
            pop hl
            push hl
            ld a, l                 ; the pattern: PAT_PAGE + n / 64, (n & 63) * 128
            rlca
            rlca
            and 3
            ld b, a
            ld a, h
            add a, a
            add a, a
            or b
            add a, PAT_PAGE
            nextreg $57, a
            ld a, l
            and 63
            ld h, 0
            ld l, a
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld a, h
            or WINDOW >> 8
            ld h, a                 ; HL = the pattern
            ld b, 8                 ; 8 pairs of columns
mp_pair:
            push bc
            push hl
            push de
            ld b, 16                ; 16 rows
            ld a, c
            ld (mp_h), a
mp_row:
            ld a, 16                ; rows past the frame's: 0
            sub b
            ld c, a                 ; C = the row
            ld a, (mp_h)
            cp c
            ld a, 0
            jp c, mp_put
            jp z, mp_put
            ld a, (de)              ; the left pixel
            call nibble
            rlca
            rlca
            rlca
            rlca
            ld c, a
            push hl
            ld a, (mp_h)            ; the right: a column on
            ld l, a
            ld h, 0
            add hl, de
            ld a, (hl)
            pop hl
            call nibble
            or c
            inc de
mp_put:
            ld (hl), a
            ld a, l
            add a, 8
            ld l, a
            jp nc, mp_nc
            inc h
mp_nc:
            djnz mp_row
            pop de                  ; the next pair: 2 columns on
            ld a, (mp_h)
            add a, a
            ld l, a
            ld h, 0
            add hl, de
            ex de, hl
            pop hl
            inc hl
            pop bc
            ld a, (mp_h)
            ld c, a
            djnz mp_pair
            pop hl
            inc hl
            ld a, h
            cp NUM_FRAMES >> 8
            jp nz, mp_item
            ld a, l
            cp NUM_FRAMES & $FF
            jp nz, mp_item
            ret

; a pixel as a 4-bit colour (see-through 0)
nibble:
            cp $FF
            jp nz, nb_c
            xor a
nb_c:
            and 15
            ret

; item HL of LEMMINGS.BIN (at LEM_PAGE): DE = its pixels at SRC, B x C
lem_item:
            ld a, LEM_PAGE

; item HL of the item bank from page A (header 256 bytes): DE = its pixels
; at SRC (slots 2-3), B x C
bank_item:
            ld (bi_page), a
            ld d, h
            ld e, l
            add hl, hl
            add hl, de
            add hl, hl
            ld de, 256 + SRC
            add hl, de
            nextreg $52, a
            ld b, (hl)
            inc hl
            ld c, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld a, (hl)
            ld d, a
            inc hl
            rlca
            rlca
            rlca
            and 7
            ld l, (hl)
            sla l
            sla l
            sla l
            or l
            ld hl, bi_page
            add a, (hl)
            nextreg $52, a
            inc a
            nextreg $53, a
            ld a, d
            and $1F
            or SRC >> 8
            ld d, a
            ret

; the panel (LEMMINGS.BIN's two 160x40 items) on Layer 2's rows 188-227
panel_draw:
            ld a, LEM_PAGE
            nextreg $57, a
            ld hl, (WINDOW + 212)
            push hl
            ld de, 0
            call pd_half
            pop hl
            inc hl
            ld de, 160
pd_half:
            push de
            call lem_item           ; DE = its pixels (40 a column)
            pop hl
            ld b, 160
pd_col:
            push bc
            push hl
            push de
            call l2_col
            ld de, PANEL_TOP
            add hl, de
            pop de
            ld b, 40
pd_px:
            ld a, (de)
            cp $FF
            jp nz, pd_put
            xor a
pd_put:
            ld (hl), a
            inc hl
            inc de
            djnz pd_px
            pop hl
            inc hl
            pop bc
            djnz pd_col
            ret

; all the sprites hidden, the cursor's pattern made
sprites_init:
            ld bc, SPR_SLOT
            xor a
            out (c), a
            ld b, 128
            ld c, SPR_ATTR
si_hide:
            xor a
            out (c), a
            out (c), a
            out (c), a
            out (c), a              ; (not visible)
            out (c), a
            djnz si_hide
            ld bc, SPR_SLOT         ; the cursors: patterns 126 (the box) and 127 (the cross)
            ld a, CURSOR_SPR >> 1
            out (c), a
            ld hl, cursor_box
            ld b, 128
            ld c, SPR_PAT
            otir
            ld b, 128
            ld hl, cursor_pat
            otir
            ld hl, spr_last         ; every lemming's pattern to be made
            ld b, NUM_LEMS * 3
si_last:
            ld (hl), $FF
            inc hl
            djnz si_last
            ret

; the original's two cursors (drawn at 5827h, the box while a lemming's name
; is shown, DS:001A), 14x14 at (x - 7, y - 7), in the level's colours 1-3
cursor_pat:
            db $00, $00, $00, $32, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $32, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $32, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $20, $20, $20, $11, $03, $03, $03, $00
            db $30, $30, $30, $11, $02, $02, $02, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $23, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $23, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $23, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
cursor_box:
            db $22, $33, $00, $11, $00, $33, $22, $00
            db $20, $00, $00, $00, $00, $00, $02, $00
            db $30, $00, $00, $00, $00, $00, $03, $00
            db $30, $00, $00, $00, $00, $00, $03, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $10, $00, $00, $00, $00, $00, $01, $00
            db $10, $00, $00, $00, $00, $00, $01, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $30, $00, $00, $00, $00, $00, $03, $00
            db $30, $00, $00, $00, $00, $00, $03, $00
            db $20, $00, $00, $00, $00, $00, $02, $00
            db $22, $33, $00, $11, $00, $33, $22, $00
            db $00, $00, $00, $00, $00, $00, $00, $00
            db $00, $00, $00, $00, $00, $00, $00, $00

; the cursor's sprite at (cur_x, cur_y)
cursor_show:
            ld bc, SPR_SLOT
            ld a, CURSOR_SPR
            out (c), a
            ld c, SPR_ATTR
            ld hl, (cur_x)
            ld de, -7
            add hl, de
            out (c), l              ; x
            ld a, (cur_y)
            sub 7
            out (c), a              ; y
            ld a, h                 ; x's 9th bit
            and 1
            out (c), a
            ld a, $C0 | (CURSOR_SPR >> 1)
            out (c), a
            ld a, (name_on)         ; the box over a lemming (pattern 126), else the cross (127)
            cpl
            and $40
            or $80
            out (c), a
            ret

; every lemming's sprite from its record: its frame, where it is
sprites_update:
            call boom_hide
            ld ix, lem_tab
            ld iy, spr_last
            ld a, 0
su_loop:
            ld (su_n), a
            ld hl, released
            cp (hl)
            jp nc, su_hide          ; (not out yet)
            ld a, (ix + L_GONE)
            inc a
            jp z, su_hide
            ld a, (ix + L_ANIM + 1) ; the explosion: its own 4 sprites (frame 0), then particles
            cp A_EXPLODE >> 8
            jp nz, su_live
            ld a, (ix + L_ANIM)
            cp A_EXPLODE & $FF
            jp nz, su_live
            ld a, (ix + L_FRAME)
            or a
            call z, boom_show
            jp su_hide
su_live:
            ld l, (ix + L_X)        ; screen x = x + its offset - scroll
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            ld de, (scroll)
            or a
            sbc hl, de
            jp p, su_xin            ; (part off the left: x 497-511, as the 9-bit x wraps)
            ld de, 16
            push hl
            add hl, de
            bit 7, h
            pop hl
            jp nz, su_hide
            ld a, h
            and 1
            ld h, a
            jp su_xok
su_xin:
            ld de, 320
            push hl
            sbc hl, de
            pop hl
            jp nc, su_hide
su_xok:
            ld (su_x), hl
            ld l, (ix + L_Y)        ; its top row in the view: y - 16 + its offset
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            ld de, -16
            add hl, de
            ld de, -VIEW_H          ; wholly below the view? (top >= 160)
            push hl
            add hl, de
            bit 7, h
            pop hl
            jp z, su_hide
            ld de, 16               ; wholly above?
            push hl
            add hl, de
            bit 7, h
            pop hl
            jp nz, su_hide
            ld (su_top), hl
            ld a, (ix + L_FRAME)    ; its frame: the animation's + frame (+ frames each way if facing left)
            ld c, a
            cp 16                   ; (a digger's 11h, just given the skill: frame 0)
            jp c, su_fok
            ld a, (ix + L_ANIM)
            cp A_DIG
            jp nz, su_fok
            ld a, (ix + L_ANIM + 1)
            or a
            jp nz, su_fok
            ld c, 0
su_fok:
            ld a, (ix + L_DIR)
            dec a
            jp z, su_right
            ld a, c
            add a, (ix + L_NFR)
            ld c, a
su_right:
            ld l, (ix + L_ANIM)
            ld h, (ix + L_ANIM + 1)
            ld b, 0
            add hl, bc
            ld (su_item), hl
            ld a, (su_top + 1)      ; the same pattern as last time? (item, top row if clipped)
            or a
            ld a, (su_top)
            jp nz, su_key           ; (above the view: clipped)
            cp VIEW_H - 15
            jp nc, su_key           ; (below: clipped)
            ld a, $80               ; (not clipped)
su_key:
            ld c, a
            ld a, (iy + 0)
            cp l
            jp nz, su_pat
            ld a, (iy + 1)
            cp h
            jp nz, su_pat
            ld a, (iy + 2)
            cp c
            jp z, su_attr
su_pat:
            ld (iy + 0), l
            ld (iy + 1), h
            ld (iy + 2), c
            call spr_pattern
su_attr:
            ld bc, SPR_SLOT
            ld a, (su_n)
            out (c), a
            ld c, SPR_ATTR
            ld hl, (su_x)
            out (c), l
            ld hl, (su_top)
            ld de, VIEW_TOP
            add hl, de
            out (c), l              ; y
            ld a, h                 ; (y's 9th bit later)
            ld (su_y8), a
            ld a, (su_x + 1)
            and 1
            out (c), a
            ld a, (su_n)
            srl a
            or $C0
            out (c), a
            ld a, (su_n)
            and 1
            rrca
            rrca
            or $80
            ld e, a
            ld a, (su_y8)
            and 1
            or e
            out (c), a
            jp su_next
su_hide:
            ld bc, SPR_SLOT
            ld a, (su_n)
            out (c), a
            ld c, SPR_ATTR
            xor a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
            out (c), a
su_next:
            ld de, LREC
            add ix, de
            inc iy
            inc iy
            inc iy
            ld a, (su_n)
            inc a
            cp NUM_LEMS
            jp nz, su_loop
            ret

; pattern su_n from frame su_item, its rows outside the view (top row su_top) empty
spr_pattern:
            ld hl, (su_item)        ; its pattern: PAT_PAGE + n / 64 in slot 2, (n & 63) * 128
            ld a, l
            rlca
            rlca
            and 3
            ld b, a
            ld a, h
            add a, a
            add a, a
            or b
            add a, PAT_PAGE
            nextreg $52, a
            ld a, l
            and 63
            ld h, 0
            ld l, a
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, SRC
            add hl, de
            push hl
            ld bc, SPR_SLOT
            ld a, (su_n)
            srl a
            jp nc, spp_even
            or $80
spp_even:
            out (c), a
            pop hl
            ld de, (su_top)         ; the row of each: top .. top + 15
            ld a, 16
spp_row:
            push af
            ld bc, 8 * 256 + SPR_PAT
            bit 7, d                ; above the view, or below it: empty
            jp nz, spp_empty
            ld a, d
            or a
            jp nz, spp_empty
            ld a, e
            cp VIEW_H
            jp nc, spp_empty
            otir
            jp spp_next
spp_empty:
            xor a
spp_e:
            out (c), a
            inc hl
            djnz spp_e
spp_next:
            inc de
            pop af
            dec a
            jp nz, spp_row
            ret
