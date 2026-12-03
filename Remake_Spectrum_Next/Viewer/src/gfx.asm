; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; gfx.asm: Layer 2 (320x256, a column at a time: column x is in page L2_PAGE +
; x / 32, at E000h + (x & 31) * 256 + y through slot 7), the palette, the
; text, the converter's item banks drawn on the screen, and the level buffer
; (1600 x 160, 51 columns of 160 bytes in each of its 32 pages) built from a
; level's terrain and objects as the game's level is.

; ------------------------------------------------------------------ Layer 2

; HL = column x (0-319): its page in slot 7, HL = its top (A changes)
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

; HL = x, DE = width, B = y, C = height, A = the colour (all on the screen)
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

; the whole screen in the viewer's background
cls:
            ld hl, 0
            ld de, 320
            ld bc, 256
            ld a, UI_BG
            call fill_rect          ; (C = 0: none)
            ld b, 10
            ld a, L2_PAGE
cls_page:
            push bc
            push af
            nextreg $57, a
            ld hl, WINDOW
            ld de, WINDOW + 1
            ld bc, $1FFF
            ld (hl), UI_BG
            ldir
            pop af
            inc a
            pop bc
            djnz cls_page
            ret

; the picture's area (VIEW_TOP, 160 rows) in colour A
view_clear:
            ld hl, 0
            ld de, 320
            ld b, VIEW_TOP
            ld c, VIEW_H
            jp fill_rect

; an outline: HL = x, DE = width, B = y, C = height, A = the colour (on the screen)
box:
            ld (bx_col), a
            push hl
            push de
            push bc
            ld c, 1                 ; the top
            call fill_rect
            pop bc
            pop de
            pop hl
            push hl
            push de
            push bc
            ld a, b                 ; the bottom
            add a, c
            dec a
            ld b, a
            ld c, 1
            ld a, (bx_col)
            call fill_rect
            pop bc
            pop de
            pop hl
            push hl
            push de
            push bc
            ld de, 1                ; the left
            ld a, (bx_col)
            call fill_rect
            pop bc
            pop de
            pop hl
            add hl, de              ; the right
            dec hl
            ld de, 1
            ld a, (bx_col)
            jp fill_rect

; carry if HL < DE, as signed numbers (HL, DE kept; A changes)
slt:
            push hl
            push de
            ld a, h
            xor $80
            ld h, a
            ld a, d
            xor $80
            ld d, a
            or a
            sbc hl, de
            pop de
            pop hl
            ret

; HL = the larger of HL and DE (signed)
smax:
            call slt
            ret nc
            ld h, d
            ld l, e
            ret

; HL = the smaller of HL and DE (signed)
smin:
            ex de, hl
            call slt                ; (the first less than the second)
            ex de, hl
            ret nc
            ld h, d
            ld l, e
            ret

; an outline clipped to the picture's area: (cb_x, cb_y) signed, cb_w x cb_h, in colour A
cbox:
            ld (bx_col), a
            ld hl, (cb_y)           ; the top
            call cb_hline
            ld hl, (cb_y)           ; the bottom
            ld de, (cb_h)
            add hl, de
            dec hl
            call cb_hline
            ld hl, (cb_x)           ; the left
            call cb_vline
            ld hl, (cb_x)           ; the right
            ld de, (cb_w)
            add hl, de
            dec hl
; the column HL from cb_y, cb_h long, within the picture's area
cb_vline:
            ld de, 0
            call slt
            ret c
            ld de, 320
            call slt
            ret nc
            ld (cb_t), hl
            ld hl, (cb_y)
            ld de, VIEW_TOP
            call smax
            push hl
            ld hl, (cb_y)
            ld de, (cb_h)
            add hl, de
            ld de, VIEW_TOP + VIEW_H
            call smin
            pop de                  ; DE = from, HL = to
            call slt
            ret c
            or a
            sbc hl, de
            ret z
            ld c, l
            ld b, e
            ld hl, (cb_t)
            ld de, 1
            ld a, (bx_col)
            jp fill_rect
; the row HL from cb_x, cb_w long, if within the picture's area
cb_hline:
            ld de, VIEW_TOP
            call slt
            ret c
            ld de, VIEW_TOP + VIEW_H
            call slt
            ret nc
            ld a, l
            ld (cb_t), a
            ld hl, (cb_x)
            ld de, 0
            call smax
            push hl
            ld hl, (cb_x)
            ld de, (cb_w)
            add hl, de
            ld de, 320
            call smin
            pop de
            call slt
            ret c
            or a
            sbc hl, de
            ret z
            ex de, hl               ; HL = x, DE = the width
            ld a, (cb_t)
            ld b, a
            ld c, 1
            ld a, (bx_col)
            jp fill_rect

; ------------------------------------------------------------------ the palette

; colour A from the VGA colour at HL (3 bytes, 0-63 each), HL on past it (BC changes)
pal_set:
            nextreg $40, a
            ld a, (hl)
            call six_to3
            rrca                    ; red in bits 7-5
            rrca
            rrca
            ld b, a
            inc hl
            ld a, (hl)
            call six_to3
            add a, a                ; green in bits 4-2
            add a, a
            or b
            ld b, a
            inc hl
            ld a, (hl)
            call six_to3
            inc hl
            ld c, a
            srl a                   ; blue's top two bits in 1-0, its lowest in the second byte
            or b
            cp $E3                  ; (not Layer 2's transparent colour: a shade less blue)
            jp nz, ps_put
            dec a
ps_put:
            nextreg $44, a
            ld a, c
            and 1
            nextreg $44, a
            ret

six_to3:
            push hl
            ld hl, pal_6to3
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, (hl)
            pop hl
            ret

; the game's 16 colours in level pictures: 0-6 the fixed ones (LEMMINGS.BIN),
; 7 and 8-15 from the 8 at HL (a style's or a special picture's, as the game)
game_pal:
            ld (gp_cust), hl
            xor a
gp_one:
            ld (gp_base), a
            ld hl, fixed_pal
            ld b, 7
gp_fix:
            push bc
            ld a, (gp_base)
            add a, 7
            sub b
            call pal_set
            pop bc
            djnz gp_fix
            ld hl, (gp_cust)
            ld a, (gp_base)
            add a, 7
            call pal_set
            ld hl, (gp_cust)
            ld b, 8
gp_cus:
            push bc
            ld a, (gp_base)
            add a, 16
            sub b
            call pal_set
            pop bc
            djnz gp_cus
            ret

; the viewer's own colours, F0h-F7h (9-bit: RRRGGGBB, then B's lowest bit)
ui_palette:
            nextreg $40, UI_BG
            ld hl, ui_cols
            ld b, 16
up_loop:
            ld a, (hl)
            nextreg $44, a
            inc hl
            djnz up_loop
            ret
ui_cols:    db $02, 0               ; F0h: the background, dark blue
            db $DB, 0               ; F1h: text, light grey
            db $FC, 0               ; F2h: yellow
            db $92, 0               ; F3h: grey
            db $E4, 1               ; F4h: red
            db $38, 1               ; F5h: green
            db $1F, 1               ; F6h: cyan (outlines)
            db $5D, 0               ; F7h: the volume bars, light green

; ------------------------------------------------------------------ text

; The 48K ROM's letters (copied at the start), 6 pixels wide: each letter's
; columns 1-6 (its first and last are empty), so 53 to a line.

; the string at HL (0 at its end) at (tx_x, tx_y) in tx_fg on tx_bg; tx_x moves on; HL at the 0
print_str:
            ld a, (hl)
            or a
            ret z
            inc hl
            push hl
            call print_char
            pop hl
            jp print_str

; the string after the call
pr:
            pop hl
            call print_str
            inc hl
            jp (hl)

; HL as a number
print_num:
            call num_str
            jp print_str

; A as a number
print_a:
            ld l, a
            ld h, 0
            jp print_num

; the letter A
print_char:
            sub 32
            jp nc, pch_1
            xor a
pch_1:
            cp 96
            jp c, pch_2
            xor a
pch_2:
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, font
            add hl, de
            ex de, hl
            ld c, $40
pch_col:
            push de
            push bc
            ld hl, (tx_x)
            call l2_col
            ld a, (tx_y)
            ld l, a
            pop bc
            ld b, 8
pch_row:
            ld a, (de)
            and c
            ld a, (tx_bg)
            jp z, pch_put
            ld a, (tx_fg)
pch_put:
            ld (hl), a
            inc l
            inc de
            djnz pch_row
            ld hl, (tx_x)
            inc hl
            ld (tx_x), hl
            pop de
            srl c
            ld a, c
            cp 1
            jp nz, pch_col
            ret

; the text's place: DE = x, B = y, A = the colour (on the background)
at:
            ld (tx_x), de
            ld (tx_fg), a
            ld a, b
            ld (tx_y), a
            ld a, UI_BG
            ld (tx_bg), a
            ret

; HL = the number as digits (num_buf), no leading zeros
num_str:
            ld de, num_buf
            ld bc, -10000
            call ns_digit
            ld bc, -1000
            call ns_digit
            ld bc, -100
            call ns_digit
            ld bc, -10
            call ns_digit
            ld a, l
            add a, '0'
            ld (de), a
            inc de
            xor a
            ld (de), a
            ld hl, num_buf
            ret
ns_digit:
            ld a, '0' - 1
nd_loop:
            inc a
            add hl, bc
            jp c, nd_loop
            sbc hl, bc
            cp '0'
            jp nz, nd_put
            push hl
            ld hl, num_buf
            or a
            sbc hl, de
            pop hl
            ret z
            ld a, '0'
nd_put:
            ld (de), a
            inc de
            ret

; A (0-255) as three digits at HL
dig3:
            ld b, '0' - 1
d3_h:
            inc b
            sub 100
            jp nc, d3_h
            add a, 100
            ld (hl), b
            inc hl
            ld b, '0' - 1
d3_t:
            inc b
            sub 10
            jp nc, d3_t
            add a, 10 + '0'
            ld (hl), b
            inc hl
            ld (hl), a
            ret

; ------------------------------------------------------------------ the item banks

; Item HL of the bank in pages A on (LEMMINGS.BIN or STYLEn.BIN): it_w,
; it_h, and its pixels at it_src, in slot 0 (it_page there, the next in slot
; 1; the pixels are a column at a time, see-through FFh)
item_get:
            ld (it_bank), a
            nextreg $50, a
            inc a
            nextreg $51, a
            ld a, (SRC)             ; the item table after the header: 256 bytes ("LM") or 1024 ("ST")
            ld de, 256
            cp 'L'
            jp z, ig_tab
            ld de, 1024
ig_tab:
            ld b, h
            ld c, l
            add hl, hl
            add hl, bc
            add hl, hl
            add hl, de
            ld a, (hl)
            ld (it_w), a
            inc hl
            ld a, (hl)
            ld (it_h), a
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld a, (hl)              ; offset >> 13: the page
            add a, a
            add a, a
            add a, a
            ld c, a
            ld a, d
            rlca
            rlca
            rlca
            and $07
            or c
            ld c, a
            ld a, (it_bank)
            add a, c
            ld (it_page), a
            nextreg $50, a
            inc a
            nextreg $51, a
            ld a, d
            and $1F
            ld d, a
            ld (it_src), de
            ret

; bl_src on to the next column (it_h on), kept in slot 0's 8K by moving the pages on
src_next:
            ld hl, (bl_src)
            ld a, (it_h)
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            cp $20
            jp c, sn_ok
            sub $20
            ld h, a
            ld a, (it_page)
            inc a
            ld (it_page), a
            nextreg $50, a
            inc a
            nextreg $51, a
sn_ok:
            ld (bl_src), hl
            ret

; DE = the column's first pixel to read (its last when upside down)
src_start:
            ld de, (bl_src)
            ld a, (bl_flip)
            or a
            ret z
            ld a, (it_h)
            dec a
            add a, e
            ld e, a
            adc a, d
            sub e
            ld d, a
            ret

; A = the pixel at DE, DE on (back when upside down)
src_pixel:
            ld a, (bl_flip)
            or a
            ld a, (de)
            jp nz, sp_back
            inc de
            ret
sp_back:
            dec de
            ret

; The item (item_get) on the screen at (bl_x, bl_y), signed, bl_z times as
; big, upside down if bl_flip; see-through pixels left, or in colour
; bl_opaque (TRANSP: left). Clipped to columns 0-319 and the picture's rows.
blit:
            ld hl, (it_src)
            ld (bl_src), hl
            ld a, (it_w)
            ld (bl_cols), a
            ld hl, (bl_x)
            ld (bl_cx), hl
bl_col:
            ld a, (bl_z)
            ld (bl_zx), a
bl_rep:
            ld hl, (bl_cx)
            bit 7, h
            jp nz, bl_skip
            ld de, 320
            or a
            sbc hl, de
            jp nc, bl_skip
            ld hl, (bl_cx)
            call l2_col
            call src_start
            ld bc, (bl_y)
            ld a, (it_h)
            ld (bl_rows), a
bl_px:
            call src_pixel
            ld (bl_v), a
            ld a, (bl_z)
            ld (bl_zy), a
bl_zrow:
            ld a, b
            or a
            jp nz, bl_ny
            ld a, c
            cp VIEW_TOP
            jp c, bl_ny
            cp VIEW_TOP + VIEW_H
            jp nc, bl_ny
            ld l, a
            ld a, (bl_v)
            cp TRANSP
            jp nz, bl_put
            ld a, (bl_opaque)
            cp TRANSP
            jp z, bl_ny
bl_put:
            ld (hl), a
bl_ny:
            inc bc
            ld a, (bl_zy)
            dec a
            ld (bl_zy), a
            jp nz, bl_zrow
            ld a, (bl_rows)
            dec a
            ld (bl_rows), a
            jp nz, bl_px
bl_skip:
            ld hl, (bl_cx)
            inc hl
            ld (bl_cx), hl
            ld a, (bl_zx)
            dec a
            ld (bl_zx), a
            jp nz, bl_rep
            call src_next
            ld a, (bl_cols)
            dec a
            ld (bl_cols), a
            jp nz, bl_col
            ret

; ------------------------------------------------------------------ the level buffer

; HL = column X (0-1599) -> A = its page, DE = its offset in the page (X mod 51) * 160
lvl_pos:
            ld a, LVL_PAGE
            ld de, LVL_COLS
lp_div:
            or a
            sbc hl, de
            jp c, lp_got
            inc a
            jp lp_div
lp_got:
            add hl, de
            ld d, l
            ld e, VIEW_H
            mul d, e
            ret

; all 32 pages to 0 (nothing there)
lvl_clear:
            ld a, LVL_PAGE
            ld b, 32
lcl_page:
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
            djnz lcl_page
            ret

; 320 columns of the level buffer from column HL on, in the picture's area
lvl_show:
            ld (ls_x), hl
            ld hl, 0
            ld (ls_dx), hl
ls_col:
            ld hl, (ls_x)
            call lvl_pos
            nextreg $50, a
            push de                 ; (SRC is 0)
            ld hl, (ls_dx)
            call l2_col
            ld l, VIEW_TOP
            ex de, hl
            pop hl
            ld bc, VIEW_H
            ldir
            ld hl, (ls_x)
            inc hl
            ld (ls_x), hl
            ld hl, (ls_dx)
            inc hl
            ld (ls_dx), hl
            ld de, 320
            or a
            sbc hl, de
            jp nz, ls_col
            ret

; The item (item_get, a style's) into the level buffer at (lp_x, lp_y),
; signed, upside down if bl_flip, as lp_mode says. These are vgalemmi.exe's
; rules (its drawing routine at 8822h; "terrain" there is a colour of 8-15,
; whatever drew it):
;   0  terrain: over what is there
;   1  terrain: only where there is no terrain
;   2  terrain: rubbed out (to 0)
;   3  an object: over what is there
;   4  an object behind: its whole rectangle where there is no terrain, its
;      see-through pixels as 0
;   5  an object only on terrain: where there is terrain, in colour 4, or 5
;      where the object's colour is odd
; The game draws the objects on the screen, over the level, each frame; the
; viewer, which shows them still, draws them into its copy of the level.
lvl_draw:
            ld hl, (it_src)
            ld (bl_src), hl
            ld a, (it_w)
            ld (bl_cols), a
            ld hl, (lp_x)
            ld (bl_cx), hl
ld_col:
            ld hl, (bl_cx)
            bit 7, h
            jp nz, ld_next
            ld de, 1600
            or a
            sbc hl, de
            jp nc, ld_next
            ld hl, (bl_cx)
            call lvl_pos
            nextreg $57, a
            ld hl, WINDOW
            add hl, de
            ld (ld_base), hl
            call src_start
            ld bc, (lp_y)
            ld a, (it_h)
            ld (bl_rows), a
ld_px:
            call src_pixel
            ld (bl_v), a
            ld a, b
            or a
            jp nz, ld_ny
            ld a, c
            cp VIEW_H
            jp nc, ld_ny
            ld hl, (ld_base)
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, (lp_mode)
            cp 4
            jp z, ld_behind
            ld a, (bl_v)
            cp TRANSP
            jp z, ld_ny
            ld a, (lp_mode)
            cp 2
            jp z, ld_erase
            jp c, ld_terrain
            cp 3
            jp z, ld_put
            bit 3, (hl)             ; 5: only on terrain
            jp z, ld_ny
            ld a, (bl_v)
            and 1
            or 4
            ld (hl), a
            jp ld_ny
ld_behind:
            bit 3, (hl)
            jp nz, ld_ny
            ld a, (bl_v)
            cp TRANSP
            jp nz, ld_put
            xor a
            ld (hl), a
            jp ld_ny
ld_terrain:
            or a
            jp z, ld_put
            bit 3, (hl)             ; 1: under
            jp nz, ld_ny
ld_put:
            ld a, (bl_v)
            ld (hl), a
            jp ld_ny
ld_erase:
            ld (hl), 0
ld_ny:
            inc bc
            ld a, (bl_rows)
            dec a
            ld (bl_rows), a
            jp nz, ld_px
ld_next:
            ld hl, (bl_cx)
            inc hl
            ld (bl_cx), hl
            call src_next
            ld a, (bl_cols)
            dec a
            ld (bl_cols), a
            jp nz, ld_col
            ret

; ------------------------------------------------------------------ the files

; STYLEn.BIN (A = n) into pages STY_PAGE on, if it isn't there: its header
; to sty_hdr (its colours, pieces, objects)
style_load:
            ld hl, cur_style
            cp (hl)
            ret z
            ld (hl), a
            add a, '0'
            ld (sty_name + 13), a
            ld ix, sty_name
            ld a, STY_PAGE
            ld b, 21
            call load_file
            jp c, sl_bad
            ld a, STY_PAGE
            nextreg $57, a
            ld hl, WINDOW
            ld de, sty_hdr
            ld bc, 1024
            ldir
            ret
sl_bad:
            ld a, $FF
            ld (cur_style), a
            ret

; SPECn.BIN (A = n) into the level buffer; its colours to spec_pal
spec_load:
            add a, '0'
            ld (spec_name + 12), a
            ld ix, spec_name
            ld a, LVL_PAGE
            ld b, 32
            call load_file
            ret c
            ld a, LVL_PAGE + 31     ; (after column 1599: page 31's 19th)
            nextreg $57, a
            ld hl, WINDOW + 19 * VIEW_H
            ld de, spec_pal
            ld bc, 24
            ldir
            ld hl, spec_pal         ; the first (colours 7 and 8) dark yellow, for the bricks, as the game's 1A7Bh
            ld (hl), 31
            inc hl
            ld (hl), 31
            inc hl
            ld (hl), 0
            ret

; HL = the word at HL, big-endian (as a level's)
be_word:
            ld a, (hl)
            inc hl
            ld l, (hl)
            ld h, a
            ret

; The level in lvl_rec into the level buffer: its style's pieces, the
; special picture (if any) first, then the terrain, then the objects, each
; in the order the level lists them
lvl_build:
            ld a, (lvl_rec + 27)    ; the style (word 13)
            call style_load
            ld a, (lvl_rec + 29)    ; the special picture (word 14): 1-4
            or a
            jp z, lb_clear
            dec a
            call spec_load
            jp lb_terrain
lb_clear:
            call lvl_clear
lb_terrain:
            ld hl, lvl_rec + $120   ; up to 400 pieces, 4 bytes each
            ld bc, 400
lb_piece:
            ld a, (hl)              ; the list ends at the first whose first word is FFFFh (as the game's 374Fh)
            inc hl
            and (hl)
            dec hl
            inc a
            jp z, lb_objects
            push bc
            push hl
            call lb_one_piece
            pop hl
            pop bc
            inc hl
            inc hl
            inc hl
            inc hl
            dec bc
            ld a, b
            or c
            jp nz, lb_piece
lb_objects:
            ld hl, lvl_rec + $20    ; 32 objects, 8 bytes each
            ld b, 32
lb_object:
            push bc
            push hl
            call lb_one_object
            pop hl
            pop bc
            ld de, 8
            add hl, de
            djnz lb_object
            ret

; the piece at HL, as the game's 7C67h reads it: flags (bit 31 under, 30
; upside down, 29 rubbed out; under wins over rubbed out), x + 16 (28-16),
; y + 4 (15-7, signed), the piece (5-0)
lb_one_piece:
            ld a, (hl)
            ld (lb_flags), a
            and $1F
            ld d, a
            inc hl
            ld e, (hl)
            ex de, hl
            ld bc, -16
            add hl, bc
            ld (lp_x), hl
            ex de, hl
            inc hl
            ld b, (hl)              ; y: (b2 << 1 | b3 >> 7), 9 bits signed
            inc hl
            ld c, (hl)
            ld a, c
            and $3F
            ld (lb_id), a
            ld a, c
            rla                     ; b3's bit 7 into the carry
            ld a, b
            rla                     ; the low 8 bits; bit 8 (b2's bit 7) into the carry
            ld l, a
            ld h, 0
            jp nc, lb_y4
            ld h, $FF               ; bit 8 set: the low 8 bits - 256
lb_y4:
            ld bc, -4
            add hl, bc
            ld (lp_y), hl
            ld a, (lb_flags)
            ld c, 1
            bit 7, a
            jp nz, lb_mode
            ld c, 2
            bit 5, a
            jp nz, lb_mode
            ld c, 0
lb_mode:
            ld a, c
            ld (lp_mode), a
            ld a, (lb_flags)
            and $40
            ld (bl_flip), a
            ld a, (lb_id)           ; its item (FFFFh: none in this style)
            add a, a
            ld l, a
            ld h, 0
            ld de, sty_hdr + 32
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            and h
            inc a
            ret z
            ld a, STY_PAGE
            call item_get
            jp lvl_draw

; the object at HL, as the game's 7BB8h reads it: x + 16, y (signed
; words), the object, its flags (40h only on terrain, which wins over 80h
; behind), 80h upside down; x 0: none
lb_one_object:
            ld a, (hl)
            inc hl
            or (hl)
            dec hl
            ret z
            push hl
            call be_word
            ld de, -16
            add hl, de
            ld (lp_x), hl
            pop hl
            inc hl
            inc hl
            push hl
            call be_word
            ld (lp_y), hl
            pop hl
            inc hl
            inc hl
            ld a, (hl)              ; the object (a word: 16 or more, none)
            inc hl
            or a
            ret nz
            ld a, (hl)
            cp 16
            ret nc
            ld (lb_id), a
            inc hl
            ld a, (hl)
            ld c, 5
            bit 6, a
            jp nz, lo_mode
            ld c, 4
            bit 7, a
            jp nz, lo_mode
            ld c, 3
lo_mode:
            ld a, c
            ld (lp_mode), a
            inc hl
            ld a, (hl)
            and $80
            ld (bl_flip), a
            ld a, (lb_id)           ; its frame: the first, or the one it starts on (if it has it)
            call obj_rec
            ld a, (ix + 2)
            cp (ix + 3)
            jp c, lo_frame
            xor a
lo_frame:
            ld e, a
            ld d, 0
            ld a, (lb_id)
            call obj_item
            ret z
            add hl, de
            ld a, STY_PAGE
            call item_get
            jp lvl_draw

; IX = object A's record (28 bytes, groundNo.dat's) in sty_hdr
obj_rec:
            push de
            ld e, a
            ld d, 28
            mul d, e
            ld ix, sty_hdr + 192
            add ix, de
            pop de
            ret

; HL = object A's first frame's item; Z if the style has none
obj_item:
            add a, a
            ld l, a
            ld h, 0
            push de
            ld de, sty_hdr + 160
            add hl, de
            pop de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            and h
            inc a
            ret z
            or 1                    ; (NZ)
            ret

; HL = terrain piece A's item; Z if the style has none
piece_item:
            add a, a
            ld l, a
            ld h, 0
            ld de, sty_hdr + 32
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            and h
            inc a
            ret z
            or 1
            ret
