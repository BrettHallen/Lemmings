; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; level.asm: a level from its Lnnn.MAP (Converter/FORMAT.md), its style's
; objects from STYLEn.BIN, and the play state set as the game sets it
; (level_init 03E7h, read_level_header 36B6h, 39CEh).

; A = the level (0-119): carry if its files can't be read
level_load:
            ld (level), a
            ld hl, map_name + 8
            call dig3
            ld ix, map_name
            ld a, MAP_PAGE
            ld b, 37
            call load_file
            ret c
            ld a, MAP_PAGE          ; its header, through slot 7
            nextreg $57, a
            ld hl, WINDOW + $20     ; the title
            ld de, title
            ld bc, 32
            ldir
            ld hl, WINDOW + $40     ; the 16 colours
            ld de, level_pal
            ld bc, 32
            ldir
            ld hl, WINDOW + $60     ; and VGA's 6-bit (the fades)
            ld de, level_pal6
            ld bc, 48
            ldir
            ld hl, WINDOW + $90     ; the drop points
            ld de, drop_pts
            ld bc, 16
            ldir
            ld hl, WINDOW + $0C     ; the skills
            ld de, skills
            ld bc, 8
            ldir
            ld a, (WINDOW + $08)    ; the release rate: interval 4 + (99 - RR) / 2 (39D6h)
            ld (rel_rate_min), a
            ld (rel_rate), a
            ld a, (WINDOW + $09)    ; the lemmings, at most 80
            cp NUM_LEMS + 1
            jp c, ll_total
            ld a, NUM_LEMS
ll_total:
            ld (total), a
            ld a, (WINDOW + $0A)
            ld (to_save), a
            ld a, (WINDOW + $17)    ; the special picture (its tune)
            ld (special), a
            ld a, (WINDOW + $06)    ; the rating and the number in it (the results)
            ld (rating), a
            ld a, (WINDOW + $07)
            ld (rating_n), a
            ld a, (WINDOW + $0B)    ; the time: minutes, 0 seconds
            ld h, a
            ld l, 0
            ld (clock), hl
            ld a, 17
            ld (clock_div), a
            ld hl, (WINDOW + $CA)   ; the scroll's range (lemconv: the playfield's
            ld de, (WINDOW + $CC)   ; edges; 0, 0 = the original's 16-1280)
            ld a, h
            or l
            or d
            or e
            jp nz, ll_range
            ld hl, SCROLL_MIN
            ld de, SCROLL_MAX
ll_range:
            ld (scroll_lo), hl
            ld (scroll_hi), de
            ld hl, (WINDOW + $14)   ; the view starts at x + 16, in the range
            ld de, 16
            add hl, de
            call scroll_clamp
            ld (scroll), hl
            ld a, (WINDOW + $16)
            call style_load
            ret c
            call objects_init
            xor a                   ; the play state (level_init 03E7h, 39CEh)
            ld (tick), a
            ld (open), a
            ld (released), a
            ld (lems_out), a
            ld (saved), a
            ld (over), a
            ld a, 20                ; the first lemming 20 ticks after the trapdoors open
            ld (rel_count), a
            call rr_interval
            ld hl, $FFFF
            ld (tp_last), hl
            call animate_objects    ; (level_init runs it once, 0495h)
            or a
            ret

; rel_int = 4 + (99 - rr) / 2
rr_interval:
            ld a, (rel_rate)
            ld b, a
            ld a, 99
            sub b
            srl a
            add a, 4
            ld (rel_int), a
            ret

; HL clamped to scroll_lo - scroll_hi
scroll_clamp:
            ld de, (scroll_hi)
            call smin
            ld de, (scroll_lo)
            jp smax

; HL = the smaller of HL and DE (signed)
smin:
            push hl
            or a
            sbc hl, de
            pop hl
            jp z, sm_ret
            jp m, sm_ret            ; (the values are small: no overflow)
            ex de, hl
sm_ret:
            ret

; HL = the larger of HL and DE (signed)
smax:
            push hl
            or a
            sbc hl, de
            pop hl
            ret p
            ex de, hl
            ret

; ------------------------------------------------------------------ the objects

; obj_tab from the level's 32 object slots and the style's object records
objects_init:
            ld ix, obj_tab
            ld iy, WINDOW + $100
            ld b, 32
oi_loop:
            push bc
            ld a, MAP_PAGE
            nextreg $57, a
            ld a, (iy + 4)
            ld (ix + O_TYPE), a
            cp $FF
            jp z, oi_next
            ld a, (iy + 0)
            ld (ix + O_X), a
            ld a, (iy + 1)
            ld (ix + O_X + 1), a
            ld a, (iy + 2)
            ld (ix + O_Y), a
            ld a, (iy + 3)
            ld (ix + O_Y + 1), a
            ld a, (iy + 5)
            ld (ix + O_DRAW), a
            ld a, (iy + 7)
            ld (ix + O_SND), a
            ld (ix + O_SHOWN), $FF
            ld a, (ix + O_TYPE)     ; its first frame's item
            add a, a
            ld e, a
            ld d, 0
            ld hl, sty_hdr + 160
            add hl, de
            ld a, (hl)
            ld (ix + O_ITEM), a
            inc hl
            ld a, (hl)
            ld (ix + O_ITEM + 1), a
            ld d, (ix + O_TYPE)     ; its record: sty_hdr + 192 + type * 28
            ld e, 28
            mul d, e
            ld hl, sty_hdr + 192
            add hl, de
            push hl
            pop iy
            ld a, (iy + 0)
            ld (ix + O_ANIM), a
            ld a, (iy + 2)
            ld (ix + O_FRAME), a
            ld a, (iy + 3)
            ld (ix + O_NFR), a
            ld a, (iy + 4)
            ld (ix + O_W), a
            ld a, (iy + 5)
            ld (ix + O_H), a
            ld l, (iy + 23)         ; the frame shown until it moves: (preview - frame 0) / frame size
            ld h, (iy + 24)
            ld e, (iy + 21)
            ld d, (iy + 22)
            or a
            sbc hl, de
            ld e, (iy + 6)
            ld d, (iy + 7)
            ld c, 0
oi_div:
            or a
            sbc hl, de
            jp c, oi_shown
            inc c
            jp oi_div
oi_shown:
            ld (ix + O_SHOW), c
            pop bc                  ; (back to this object's slot)
            push bc
            ld a, 32
            sub b
            ld l, a                 ; IY = WINDOW + 100h + n * 16
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, WINDOW + $100
            add hl, de
            push hl
            pop iy
oi_next:
            ld de, OBJ
            add ix, de
            ld de, 16
            add iy, de
            pop bc
            dec b
            jp nz, oi_loop
            ret

; ------------------------------------------------------------------ the style

; STYLEn.BIN (A = n): its first page (the header, the item table) and the
; pages from the first that holds an object's frames; the terrain pieces
; before that are passed over (the level's terrain is built already)
style_load:
            ld hl, cur_style
            cp (hl)
            ret z                   ; (carry clear)
            ld (hl), $FF
            push af
            add a, '0'
            ld (sty_name + 9), a
            ld ix, sty_name
            call file_open
            pop bc
            ret c
            push bc
            ld a, STY_PAGE
            call file_page
            ld a, STY_PAGE          ; its header
            nextreg $57, a
            ld hl, WINDOW
            ld de, sty_hdr
            ld bc, 1024
            ldir
            ld hl, $FFFF            ; the first object frame's page
            ld (sl_min), hl
            ld b, 16
            ld ix, sty_hdr + 160
sl_find:
            ld l, (ix + 0)
            ld h, (ix + 1)
            ld a, h
            and l
            inc a
            jp z, sl_none
            push bc
            call item_off           ; A = its file page
            pop bc
            ld hl, sl_min
            cp (hl)
            jp nc, sl_none
            ld (hl), a
sl_none:
            inc ix
            inc ix
            djnz sl_find
            nextreg $52, 10         ; (esxDOS's memory back)
            ld a, (sl_min)
            or a
            jp nz, sl_keep
            inc a
sl_keep:
            ld (sty_keep), a
            ld b, a                 ; pages 1 to keep - 1: passed over
            dec b
            jp z, sl_rest
sl_skip:
            push bc
            ld a, SCRATCH
            call file_page
            pop bc
            djnz sl_skip
sl_rest:
            ld a, STY_PAGE + 1
sl_page:
            push af
            call file_page
            pop af
            inc a
            ld d, a
            ld a, b
            or c
            ld a, d
            jp z, sl_end
            ld a, b
            cp $20
            ld a, d
            jp z, sl_page
sl_end:
            call file_close
            pop af
            ld (cur_style), a
            or a
            ret

; item HL of the style: its entry's file page in A, offset in the page in DE, size B x C (w x h)
item_off:
            ld d, h
            ld e, l
            add hl, hl
            add hl, de
            add hl, hl
            ld de, SRC + 1024       ; (the table follows the 1024-byte header, in page STY_PAGE)
            add hl, de
            ld a, STY_PAGE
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
            rlca                    ; page = offset >> 13
            rlca
            rlca
            and 7
            ld l, (hl)
            sla l
            sla l
            sla l
            or l
            push af
            ld a, d
            and $1F
            ld d, a
            pop af
            ret

; item HL of the style: its pixels at SRC (its page in slot 2, the next in 3), B x C
style_item:
            call item_off
            push hl
            ld hl, sty_keep         ; the page it's in here
            sub (hl)
            add a, STY_PAGE + 1
            nextreg $52, a
            inc a
            nextreg $53, a
            ld hl, SRC
            add hl, de
            ex de, hl
            pop hl
            ret
