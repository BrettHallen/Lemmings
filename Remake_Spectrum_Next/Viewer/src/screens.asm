; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; screens.asm: the six screens (keys 1-6). Each has its start (drawing it
; all) and its update (once a VGA frame, after the keys are read).
;
;   1 Levels    the 120 levels in the game's order, built as the game builds
;               them: up/down the level, left/right scroll, Enter its start
;   2 Lemmings  the 30 animations (and the skill panel), 4 times as big and
;               every frame: up/down, Space pauses, O/P slower/faster
;   3 Terrain   the 5 styles' pieces: left/right the style, up/down the piece
;   4 Objects   their objects, moving, with their trigger areas outlined
;   5 Special   the 4 special levels' pictures: up/down, left/right scroll
;   6 Music     the 21 tunes and the 18 sound effects (the Tandy driver):
;               Enter plays, Space stops, T: 70.086 or 59.923 ticks a second

; ------------------------------------------------------------------ the frame round them

screen_set:
            ld (cur_screen), a
            call cls
            call draw_frame
            ld a, (cur_screen)
            ld hl, enter_tab
            jp jump_a
screen_update:
            ld a, (cur_screen)
            ld hl, update_tab
; to the A-th word of the table at HL
jump_a:
            add a, a
            ld e, a
            ld d, 0
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            jp (hl)
enter_tab:  dw lv_enter, lm_enter, tr_enter, ob_enter, sp_enter, mu_enter
update_tab: dw lv_update, lm_update, tr_update, ob_update, sp_update, mu_update

; the title and the screens' menu (this one lit)
draw_frame:
            ld de, 8
            ld b, 9
            ld a, UI_HI
            call at
            call pr
            db "LEMMINGS", 0
            ld a, UI_DIM
            ld (tx_fg), a
            call pr
            db "   the PC version's graphics and music", 0
            ld ix, menu_tab
            ld b, 6
            ld c, 0
df_item:
            push bc
            ld e, (ix + 0)
            ld d, (ix + 1)
            ld b, (ix + 2)
            ld a, (cur_screen)
            cp c
            ld a, UI_HI
            jp z, df_lit
            ld a, UI_DIM
df_lit:
            call at
            ld l, (ix + 3)
            ld h, (ix + 4)
            call print_str
            ld de, 5
            add ix, de
            pop bc
            inc c
            djnz df_item
            ret
menu_tab:   dw 8
            db 232
            dw mn_1
            dw 104
            db 232
            dw mn_2
            dw 212
            db 232
            dw mn_3
            dw 8
            db 240
            dw mn_4
            dw 104
            db 240
            dw mn_5
            dw 212
            db 240
            dw mn_6
mn_1:       db "1 Levels", 0
mn_2:       db "2 Lemmings", 0
mn_3:       db "3 Terrain", 0
mn_4:       db "4 Objects", 0
mn_5:       db "5 Special", 0
mn_6:       db "6 Music", 0

; the keys' line under the title: the string after the call
help:
            ld de, 8
            ld b, 18
            ld a, UI_DIM
            call at
            jp pr

; the text lines under the picture
info_clear:
            ld hl, 0
            ld de, 320
            ld b, INFO_TOP
            ld c, 40
            ld a, UI_BG
            jp fill_rect
; the text to the start of line A, in UI_TEXT
info:
            add a, a
            add a, a
            add a, a
            add a, INFO_TOP
            ld b, a
            ld de, 8
            ld a, UI_TEXT
            jp at
; the text's colour UI_HI
hi:
            ld a, UI_HI
            ld (tx_fg), a
            ret

; HL = the A-th of the strings (each 0-ended) from HL
str_nth:
            or a
            ret z
            ld b, a
snth_skip:
            ld a, (hl)
            inc hl
            or a
            jp nz, snth_skip
            djnz snth_skip
            ret

; the big-endian word at HL, as a number
print_be:
            call be_word
            jp print_num

; A = from, C = the step (1 or FFh), B = how many there are, HL = their
; table (words, FFFFh none) -> A = the next one there is (A itself if none)
next_valid:
            ld (nv_tab), hl
            ld d, b
            ld e, b
nv_loop:
            add a, c
            cp d
            jp c, nv_in
            ld a, 0
            bit 7, c
            jp z, nv_in
            ld a, d
            dec a
nv_in:
            push af
            add a, a
            ld l, a
            ld h, 0
            push de
            ld de, (nv_tab)
            add hl, de
            pop de
            ld a, (hl)
            inc hl
            and (hl)
            inc a
            jp nz, nv_found
            pop af
            dec e
            jp nz, nv_loop
            ret
nv_found:
            pop af
            ret

; bl_z: the most (up to 4) the item (item_get) fits 304 x 152 at; bl_x,
; bl_y: it centred in the picture's area
fit_zoom:
            ld c, 4
fz_try:
            ld a, (it_w)
            ld e, a
            ld d, c
            mul d, e
            ld hl, 304
            or a
            sbc hl, de
            jp c, fz_less
            ld a, (it_h)
            ld e, a
            ld d, c
            mul d, e
            ld hl, 152
            or a
            sbc hl, de
            jp nc, fz_got
fz_less:
            dec c
            jp nz, fz_try
            inc c
fz_got:
            ld a, c
            ld (bl_z), a
            ld a, (it_w)
            ld e, a
            ld d, c
            mul d, e
            ld hl, 320
            or a
            sbc hl, de
            sra h
            rr l
            ld (bl_x), hl
            ld a, (it_h)
            ld e, a
            ld d, c
            mul d, e
            ld hl, VIEW_H
            or a
            sbc hl, de
            sra h
            rr l
            ld de, VIEW_TOP
            add hl, de
            ld (bl_y), hl
            ret

; drawn as it is: the right way up, see-through pixels left
blit_plain:
            xor a
            ld (bl_flip), a
            ld a, TRANSP
            ld (bl_opaque), a
            jp blit

; drawn as it is, see-through pixels in colour 0 (a frame over the last: no flicker)
blit_opaque:
            xor a
            ld (bl_flip), a
            ld (bl_opaque), a
            jp blit

; the animations' pace (O slower, P faster): NC when the next frame is due.
; It starts at the game's own: its loop moves the lemmings and the objects on
; a frame each tick, and a tick is 5 VGA frames (Original_IBM/docs/
; gameplay_mechanics.md, section 1)
anim_due:
            ld hl, (vframes)
            ld de, (anim_last)
            or a
            sbc hl, de
            ld a, (anim_speed)
            ld e, a
            ld d, 0
            or a
            sbc hl, de
            ret c
            ld hl, (vframes)
            ld (anim_last), hl
            ret
speed_keys:
            ld hl, (keys_hit)
            ld a, l
            and K_O
            jp nz, spk_slower
            ld a, h
            and K_P >> 8
            ret z
            ld a, (anim_speed)
            dec a
            ret z
            jp spk_set
spk_slower:
            ld a, (anim_speed)
            cp 35
            ret z
            inc a
spk_set:
            ld (anim_speed), a
; line 3: the pace
speed_info:
            ld a, 3
            call info
            call pr
            db "Speed: a frame every ", 0
            ld a, (anim_speed)
            call print_a
            call pr
            db " VGA frames (70 a second)    ", 0
            ret

; ------------------------------------------------------------------ 1: the levels

lv_enter:
            call help
            db "Up/down: level  Left/right: scroll  Enter: start", 0
            ld a, (lv_built)
            ld hl, lv_num
            cp (hl)
            call nz, lv_load
            jp lv_redraw

; L000.LVL ... (lv_num) read and built; the view at its start
lv_load:
            ld a, (lv_num)
            ld hl, lvl_name + 9
            call dig3
            ld ix, lvl_name
            ld hl, lvl_rec
            ld bc, 2048
            call load_to
            ret c
            call lvl_build
            ld a, (lv_num)
            ld (lv_built), a
; the view from the level's start (word 12), up to 1264: the game's view
; scrolls from 16 to 1280 in its own x, which is the viewer's + 16
lv_start:
            ld hl, lvl_rec + 24
            call be_word
            ld de, 1264
            call smin
            ld (lv_scroll), hl
            ret

lv_redraw:
            ld a, (lvl_rec + 27)    ; its style's colours (or its special picture's)
            call style_load
            ld hl, sty_hdr + 4
            ld a, (lvl_rec + 29)
            or a
            jp z, lr_pal
            ld hl, spec_pal
lr_pal:
            call game_pal
            call lv_info
lv_view:
            call lv_info_view
            ld hl, (lv_scroll)
            jp lvl_show

lv_update:
            ld hl, (keys_hit)
            ld a, l
            and K_UP
            jp nz, lv_prev
            ld a, l
            and K_DOWN
            jp nz, lv_next
            ld a, l
            and K_ENTER
            jp nz, lv_home
            ld hl, (keys_held)
            ld a, l
            and K_LEFT
            jp nz, lv_left
            ld a, l
            and K_RIGHT
            ret z
            ld hl, (lv_scroll)
            ld de, 8
            add hl, de
            ld de, 1264
            call smin
            jp lv_scrolled
lv_left:
            ld hl, (lv_scroll)
            ld de, -8
            add hl, de
            ld de, 0
            call smax
lv_scrolled:
            ld de, (lv_scroll)
            ld (lv_scroll), hl
            or a
            sbc hl, de
            ret z
            jp lv_view
lv_home:
            call lv_start
            jp lv_view
lv_prev:
            ld a, (lv_num)
            sub 1
            jp nc, lv_go
            ld a, NUM_LEVELS - 1
            jp lv_go
lv_next:
            ld a, (lv_num)
            inc a
            cp NUM_LEVELS
            jp c, lv_go
            xor a
lv_go:
            ld (lv_num), a
            call lv_load
            jp lv_redraw

lv_info:
            call info_clear
            xor a                   ; Fun 1: JUST DIG!
            call info
            ld a, (lv_num)
            ld c, 0
li_rate:
            cp 30
            jp c, li_rgot
            sub 30
            inc c
            jp li_rate
li_rgot:
            inc a
            push af
            ld a, c
            ld hl, ratings
            call str_nth
            call print_str
            call pr
            db " ", 0
            pop af
            call print_a
            call pr
            db ": ", 0
            call hi
            ld hl, lvl_rec + $7E0
            ld b, 32
li_title:
            push bc
            push hl
            ld a, (hl)
            call print_char
            pop hl
            inc hl
            pop bc
            djnz li_title
            ld a, 1
            call info
            call pr
            db "Lemmings ", 0
            ld hl, lvl_rec + 2
            call print_be
            call pr
            db "  To save ", 0
            ld hl, lvl_rec + 4
            call print_be
            call pr
            db "  Release rate ", 0
            ld hl, lvl_rec + 0
            call print_be
            call pr
            db "  Time ", 0
            ld hl, lvl_rec + 6
            call print_be
            call pr
            db " min", 0
            ld a, 2
            call info
            ld hl, skill_names
            ld de, lvl_rec + 8
            ld b, 4
            call li_pairs
            push hl
            push de
            ld a, 3
            call info
            pop de
            pop hl
            ld b, 4
            call li_pairs
            ld a, 4
            call info
            call pr
            db "Style ", 0
            ld a, (lvl_rec + 27)
            call print_a
            call pr
            db "  Special ", 0
            ld a, (lvl_rec + 29)
            call print_a
            call pr
            db "  Start x ", 0
            ld hl, lvl_rec + 24
            jp print_be
; B of: the name at HL, then the big-endian word at DE
li_pairs:
            push bc
            push de
            call print_str
            inc hl
            pop de
            push hl
            ex de, hl
            push hl
            call print_be
            pop hl
            inc hl
            inc hl
            ex de, hl
            pop hl
            pop bc
            djnz li_pairs
            ret
lv_info_view:
            ld de, 236
            ld b, INFO_TOP + 32
            ld a, UI_TEXT
            call at
            call pr
            db "View x ", 0
            ld hl, (lv_scroll)
            call print_num
            call pr
            db "    ", 0
            ret
ratings:    db "Fun", 0, "Tricky", 0, "Taxing", 0, "Mayhem", 0
skill_names: db "Climbers ", 0, "  Floaters ", 0, "  Bombers ", 0, "  Blockers ", 0
            db "Builders ", 0, "  Bashers ", 0, "  Miners ", 0, "  Diggers ", 0

; ------------------------------------------------------------------ 2: the lemmings

lm_enter:
            call help
            db "Up/down: animation  Space: pause  O/P: slower/faster", 0
            ld hl, sty_hdr + 4
            call game_pal
lm_redraw:
            xor a
            call view_clear
            call info_clear
            xor a
            ld (an_frame), a
            ld (an_boxed), a
            ld a, (an_num)
            cp 30
            jp z, lm_panel
            ld l, a                 ; its record: LEMMINGS.BIN's header + 32 + 6n
            ld h, 0
            ld d, h
            ld e, l
            add hl, hl
            add hl, de
            add hl, hl
            ld de, lem_hdr + 32
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld (an_first), de
            ld a, (hl)
            ld (an_frames), a
            inc hl
            ld a, (hl)
            ld (an_w), a
            add a, 4
            ld (an_cw), a
            inc hl
            ld a, (hl)
            ld (an_h), a
            add a, 4
            ld (an_ch), a
            inc hl
            ld a, (hl)
            ld (an_planes), a
            ld b, 0                 ; the frames to a row of the grid: as many as fit in 152
            ld a, 152
            ld hl, an_cw
lr_per:
            sub (hl)
            jp c, lr_pgot
            inc b
            jp lr_per
lr_pgot:
            ld a, b
            ld (an_per), a
            ld a, 1
            ld (bl_z), a
            xor a                   ; every frame, as it is, at the right
lr_grid:
            push af
            call an_cell
            ld (bl_x), hl
            ld (bl_y), bc
            pop af
            push af
            call an_item
            call blit_plain
            pop af
            inc a
            ld hl, an_frames
            cp (hl)
            jp c, lr_grid
            xor a
            call info
            call hi
            ld a, (an_num)
            ld hl, anim_names
            call str_nth
            call print_str
            ld a, 1
            call info
            call pr
            db "Animation ", 0
            ld a, (an_num)
            inc a
            call print_a
            call pr
            db " of 30 (main.dat)  ", 0
            ld a, (an_frames)
            call print_a
            call pr
            db " frames  ", 0
            ld a, (an_w)
            call print_a
            call pr
            db " x ", 0
            ld a, (an_h)
            call print_a
            ld a, 2
            call info
            ld a, (an_planes)
            call print_a
            call pr
            db " bitplanes: colours 0-", 0
            ld a, (an_planes)
            ld b, a
            ld a, 1
lr_cols:
            add a, a
            djnz lr_cols
            dec a
            call print_a
            call speed_info
            ld hl, (vframes)
            ld (anim_last), hl
            jp lm_frame

; the skill panel: its two halves (an item is up to 255 wide)
lm_panel:
            ld hl, (lem_hdr + 212)
            push hl
            ld a, LEM_PAGE
            call item_get
            ld hl, 0
            ld (bl_x), hl
            ld hl, VIEW_TOP + 60
            ld (bl_y), hl
            ld a, 1
            ld (bl_z), a
            call blit_plain
            pop hl
            inc hl
            ld a, LEM_PAGE
            call item_get
            ld hl, 160
            ld (bl_x), hl
            call blit_plain
            xor a
            call info
            call hi
            call pr
            db "The skill panel", 0
            ld a, 1
            call info
            call pr
            db "320 x 40, 4 bitplanes (main.dat)", 0
            ret

; HL = item an_first + A, got (item_get)
an_item:
            ld hl, (an_first)
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, LEM_PAGE
            jp item_get

; frame A's place in the grid: HL = x, BC = y
an_cell:
            ld c, 0
            ld hl, an_per
ac_div:
            cp (hl)
            jp c, ac_got
            sub (hl)
            inc c
            jp ac_div
ac_got:
            ld e, a
            ld a, (an_cw)
            ld d, a
            mul d, e
            ld hl, 162
            add hl, de
            push hl
            ld e, c
            ld a, (an_ch)
            ld d, a
            mul d, e
            ld hl, VIEW_TOP + 10
            add hl, de
            ld b, h
            ld c, l
            pop hl
            ret

; frame A's outline in the grid, in colour an_bcol
an_box:
            call an_cell
            dec hl
            ld a, c
            dec a
            ld b, a
            ld a, (an_w)
            add a, 2
            ld e, a
            ld d, 0
            ld a, (an_h)
            add a, 2
            ld c, a
            ld a, (an_bcol)
            jp box

; the frame an_frame: 4 times as big at the left, outlined in the grid
lm_frame:
            ld a, (an_frame)
            call an_item
            ld hl, 16
            ld (bl_x), hl
            ld hl, VIEW_TOP + 8
            ld (bl_y), hl
            ld a, 4
            ld (bl_z), a
            call blit_opaque
            xor a
            ld (an_bcol), a
            ld a, (an_boxed)
            call an_box
            ld a, UI_BOX
            ld (an_bcol), a
            ld a, (an_frame)
            ld (an_boxed), a
            call an_box
            ld a, 4
            call info
            call pr
            db "Frame ", 0
            ld a, (an_frame)
            call print_a
            call pr
            db "  ", 0
            ret

lm_update:
            ld hl, (keys_hit)
            ld a, l
            and K_UP
            jp nz, lm_prev
            ld a, l
            and K_DOWN
            jp nz, lm_next
            ld a, l
            and K_SPACE
            jp nz, lm_pause
            call speed_keys
            ld a, (an_num)
            cp 30
            ret z
            ld a, (an_pause)
            or a
            ret nz
            ld a, (an_frames)
            cp 2
            ret c
            call anim_due
            ret c
            ld a, (an_frame)
            inc a
            ld hl, an_frames
            cp (hl)
            jp c, lu_frame
            xor a
lu_frame:
            ld (an_frame), a
            jp lm_frame
lm_pause:
            ld a, (an_pause)
            xor 1
            ld (an_pause), a
            ret
lm_prev:
            ld a, (an_num)
            sub 1
            jp nc, lm_go
            ld a, 30
            jp lm_go
lm_next:
            ld a, (an_num)
            inc a
            cp 31
            jp c, lm_go
            xor a
lm_go:
            ld (an_num), a
            jp lm_redraw

anim_names: db "Walking (right)", 0, "Jumping (right)", 0, "Walking (left)", 0, "Jumping (left)", 0
            db "Digging", 0, "Climbing (right)", 0, "Climbing (left)", 0, "Drowning", 0
            db "Hoisting (right)", 0, "Hoisting (left)", 0, "Building (right)", 0, "Building (left)", 0
            db "Bashing (right)", 0, "Bashing (left)", 0, "Mining (right)", 0, "Mining (left)", 0
            db "Falling (right)", 0, "Falling (left)", 0, "Opening the umbrella (right)", 0
            db "Floating (right)", 0, "Opening the umbrella (left)", 0, "Floating (left)", 0
            db "Splatting", 0, "Exiting", 0, "Frying", 0, "Blocking", 0
            db "Shrugging (right)", 0, "Shrugging (left)", 0, "Oh no!", 0, "Exploding", 0

; ------------------------------------------------------------------ 3: the terrain pieces

; the style shown on screens 3 and 4 (the one loaded; style 0 if none)
style_sure:
            ld a, (cur_style)
            cp 5
            ret c
            xor a
            jp style_load

tr_enter:
            call help
            db "Up/down: piece  Left/right: style", 0
            call style_sure
            call tr_valid
tr_redraw:
            ld hl, sty_hdr + 4
            call game_pal
            xor a
            call view_clear
            call info_clear
            xor a
            call info
            call hi
            call pr
            db "Style ", 0
            ld a, (cur_style)
            call print_a
            call pr
            db "  terrain piece ", 0
            ld a, (tr_piece)
            call print_a
            ld a, (tr_piece)
            call piece_item
            ret z
            ld a, STY_PAGE
            call item_get
            call fit_zoom
            call blit_plain
            ld a, 1
            call info
            ld a, (it_w)
            call print_a
            call pr
            db " x ", 0
            ld a, (it_h)
            call print_a
            call pr
            db ", shown ", 0
            ld a, (bl_z)
            call print_a
            call pr
            db " times as big", 0
            ld a, 2
            call info
            call pr
            db "Pieces in this style: ", 0
            ld hl, sty_hdr + 32
            ld b, 64
            call count_valid
            call print_a
            call pr
            db " (ground", 0
            ld a, (cur_style)
            call print_a
            call pr
            db "o.dat, vgagr", 0
            ld a, (cur_style)
            call print_a
            call pr
            db ".dat)", 0
            ret

; A = how many of the B words at HL are not FFFFh
count_valid:
            ld c, 0
cv_loop:
            ld a, (hl)
            inc hl
            and (hl)
            inc hl
            inc a
            jp z, cv_none
            inc c
cv_none:
            djnz cv_loop
            ld a, c
            ret

; tr_piece: one the style has (it, or the next)
tr_valid:
            ld a, (tr_piece)
            dec a
            ld c, 1
tr_step:
            ld b, 64
            ld hl, sty_hdr + 32
            call next_valid
            ld (tr_piece), a
            ret

tr_update:
            ld hl, (keys_hit)
            ld a, l
            and K_DOWN
            jp nz, tr_next
            ld a, l
            and K_UP
            jp nz, tr_prev
            ld a, l
            and K_RIGHT
            jp nz, tr_snext
            ld a, l
            and K_LEFT
            ret z
            call style_prev
            call tr_valid
            jp tr_redraw
tr_snext:
            call style_next
            call tr_valid
            jp tr_redraw
tr_next:
            ld a, (tr_piece)
            ld c, 1
            call tr_step
            jp tr_redraw
tr_prev:
            ld a, (tr_piece)
            ld c, $FF
            call tr_step
            jp tr_redraw

style_next:
            ld a, (cur_style)
            inc a
            cp 5
            jp c, style_load
            xor a
            jp style_load
style_prev:
            ld a, (cur_style)
            sub 1
            jp nc, style_load
            ld a, 4
            jp style_load

; ------------------------------------------------------------------ 4: the objects

ob_enter:
            call help
            db "Up/down: object  Left/right: style  O/P: speed", 0
            call style_sure
            call ob_valid
ob_redraw:
            ld hl, sty_hdr + 4
            call game_pal
            xor a
            call view_clear
            call info_clear
            xor a
            ld (ob_frame), a
            call info
            call hi
            call pr
            db "Style ", 0
            ld a, (cur_style)
            call print_a
            call pr
            db "  object ", 0
            ld a, (ob_num)
            call print_a
            ld a, (ob_num)
            call obj_item
            ret z
            ld (ob_first), hl
            ld a, STY_PAGE
            call item_get
            call fit_zoom
            ld a, (ob_num)
            call obj_rec
            ld a, (ix + 3)
            ld (ob_frames), a
            ld a, 1
            call info
            ld a, (ob_frames)
            call print_a
            call pr
            db " frames from ", 0
            ld a, (ix + 2)
            call print_a
            call pr
            db "  ", 0
            ld a, (it_w)
            call print_a
            call pr
            db " x ", 0
            ld a, (it_h)
            call print_a
            call pr
            db " (x", 0
            ld a, (bl_z)
            call print_a
            call pr
            db ")  Flags ", 0
            ld a, (ix + 0)
            call print_a
            call pr
            db "  Sound ", 0
            ld a, (ix + 27)
            call print_a
            ld a, 2
            call info
            call pr
            db "Trigger: ", 0
            ld a, (ix + 20)
            cp 10
            jp c, ori_eff
            ld a, 2
ori_eff:
            ld hl, trigger_names
            call str_nth
            call print_str
            ld a, (ix + 20)
            or a
            jp z, ori_done
            call pr
            db " at ", 0
            ld l, (ix + 14)         ; (left, top - 4, in 4s; width, height 0: 256)
            ld h, (ix + 15)
            add hl, hl
            add hl, hl
            call print_num
            call pr
            db ",", 0
            ld l, (ix + 16)
            ld h, (ix + 17)
            add hl, hl
            add hl, hl
            ld de, -4
            add hl, de
            bit 7, h
            jp z, ori_y
            push hl
            call pr
            db "-", 0
            pop hl
            ld a, h
            cpl
            ld h, a
            ld a, l
            cpl
            ld l, a
            inc hl
ori_y:
            call print_num
            call pr
            db ", ", 0
            ld a, (ix + 18)
            call ob_four
            call print_num
            call pr
            db " x ", 0
            ld a, (ix + 19)
            call ob_four
            call print_num
ori_done:
            call speed_info
            ld hl, (vframes)
            ld (anim_last), hl
            jp ob_frame_draw
; HL = A * 4 (0: 256 * 4)
ob_four:
            ld l, a
            ld h, 0
            or a
            jp nz, of_n
            inc h
of_n:
            add hl, hl
            add hl, hl
            ret

; the frame ob_frame, the trigger area outlined
ob_frame_draw:
            ld hl, (ob_first)
            ld a, (ob_frame)
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, STY_PAGE
            call item_get
            call blit_opaque
            ld a, (ob_num)
            call obj_rec
            ld a, (ix + 20)
            or a
            jp z, ofd_frame
            ld l, (ix + 14)
            ld h, (ix + 15)
            add hl, hl
            add hl, hl
            call times_z
            ld de, (bl_x)
            add hl, de
            ld (cb_x), hl
            ld l, (ix + 16)
            ld h, (ix + 17)
            add hl, hl
            add hl, hl
            ld de, -4
            add hl, de
            call times_z
            ld de, (bl_y)
            add hl, de
            ld (cb_y), hl
            ld a, (ix + 18)
            call ob_four
            call times_z
            ld (cb_w), hl
            ld a, (ix + 19)
            call ob_four
            call times_z
            ld (cb_h), hl
            ld a, UI_BOX
            call cbox
ofd_frame:
            ld a, 4
            call info
            call pr
            db "Frame ", 0
            ld a, (ob_frame)
            call print_a
            call pr
            db "  ", 0
            ret
; HL = HL * bl_z
times_z:
            ld a, (bl_z)
            ld d, h
            ld e, l
tz_loop:
            dec a
            ret z
            add hl, de
            jp tz_loop

; ob_num: one the style has (it, or the next)
ob_valid:
            ld a, (ob_num)
            dec a
            ld c, 1
ob_step:
            ld b, 16
            ld hl, sty_hdr + 160
            call next_valid
            ld (ob_num), a
            ret

ob_update:
            ld hl, (keys_hit)
            ld a, l
            and K_DOWN
            jp nz, ob_next
            ld a, l
            and K_UP
            jp nz, ob_prev
            ld a, l
            and K_RIGHT
            jp nz, ob_snext
            ld a, l
            and K_LEFT
            jp nz, ob_sprev
            call speed_keys
            ld a, (ob_frames)
            cp 2
            ret c
            call anim_due
            ret c
            ld a, (ob_frame)
            inc a
            ld hl, ob_frames
            cp (hl)
            jp c, ou_frame
            xor a
ou_frame:
            ld (ob_frame), a
            ld hl, (ob_first)       ; (the first frame's size and place again)
            ld a, STY_PAGE
            call item_get
            jp ob_frame_draw
ob_sprev:
            call style_prev
            call ob_valid
            jp ob_redraw
ob_snext:
            call style_next
            call ob_valid
            jp ob_redraw
ob_next:
            ld a, (ob_num)
            ld c, 1
            call ob_step
            jp ob_redraw
ob_prev:
            ld a, (ob_num)
            ld c, $FF
            call ob_step
            jp ob_redraw

; the trigger effects (extract_graphics.py's names; 2, 3 not seen)
trigger_names:
            db "none", 0, "exit", 0, "?", 0, "?", 0, "triggered trap", 0, "drowning", 0
            db "disintegration (fire etc.)", 0, "one way left", 0, "one way right", 0, "steel", 0

; ------------------------------------------------------------------ 5: the special pictures

sp_enter:
            call help
            db "Up/down: picture  Left/right: scroll", 0
            ld a, (sp_num)
            add a, 200
            ld hl, lv_built
            cp (hl)
            call nz, sp_load
            jp sp_redraw
; SPECn.BIN into the level buffer (where the game's special levels have it)
sp_load:
            ld a, (sp_num)
            add a, 200
            ld (lv_built), a        ; (the level buffer: the levels' screen builds its level again)
            ld a, (sp_num)
            call spec_load
            ld hl, 304
            ld (sp_scroll), hl
            ret
sp_redraw:
            ld hl, spec_pal
            call game_pal
            call info_clear
            xor a
            call info
            call hi
            call pr
            db "Special picture ", 0
            ld a, (sp_num)
            inc a
            call print_a
            call pr
            db " (vgaspec", 0
            ld a, (sp_num)
            call print_a
            call pr
            db ".dat)", 0
            ld a, 1
            call info
            call pr
            db "960 x 160 at x 304 in the level, its own 8 colours", 0
            ld a, 2
            call info
            call pr
            db "Its levels play the tune ", 0
            ld a, (sp_num)
            ld hl, spec_tunes
            call str_nth
            call print_str
sp_view:
            ld de, 8
            ld b, INFO_TOP + 24
            ld a, UI_TEXT
            call at
            call pr
            db "View x ", 0
            ld hl, (sp_scroll)
            call print_num
            call pr
            db "    ", 0
            ld hl, (sp_scroll)
            jp lvl_show
spec_tunes: db "Awesome", 0, "Menace", 0, "Beast II", 0, "Beast I", 0

sp_update:
            ld hl, (keys_hit)
            ld a, l
            and K_UP
            jp nz, sp_prev
            ld a, l
            and K_DOWN
            jp nz, sp_next
            ld hl, (keys_held)
            ld a, l
            and K_LEFT
            jp nz, sp_left
            ld a, l
            and K_RIGHT
            ret z
            ld hl, (sp_scroll)
            ld de, 8
            add hl, de
            ld de, 304 + 960 - 320
            call smin
            jp sp_scrolled
sp_left:
            ld hl, (sp_scroll)
            ld de, -8
            add hl, de
            ld de, 304
            call smax
sp_scrolled:
            ld de, (sp_scroll)
            ld (sp_scroll), hl
            or a
            sbc hl, de
            ret z
            jp sp_view
sp_prev:
            ld a, (sp_num)
            dec a
            jp sp_go
sp_next:
            ld a, (sp_num)
            inc a
sp_go:
            and 3
            ld (sp_num), a
            call sp_load
            jp sp_redraw

; ------------------------------------------------------------------ 6: the music

mu_enter:
            call help
            db "Enter: play  Space: stop  T: 70/60 ticks a second", 0
            call mu_lists
            ld de, 248
            ld b, 30
            ld a, UI_DIM
            call at
            call pr
            db "The AY", 0
            ld de, 238
            ld b, 166
            call at
            call pr
            db "A  B  C  N", 0
            ld a, $FF
            ld (mu_bars), a
            ld (mu_bars + 1), a
            ld (mu_bars + 2), a
            ld (mu_bars + 3), a
            jp mu_info

; both lists
mu_lists:
            ld c, 0
ml_tunes:
            push bc
            xor a
            call mu_entry
            pop bc
            inc c
            ld a, c
            cp NUM_TUNES
            jp c, ml_tunes
            ld c, 0
ml_sfx:
            push bc
            ld a, 1
            call mu_entry
            pop bc
            inc c
            ld a, c
            cp NUM_SFX
            jp c, ml_sfx
            ret

; entry C of list A (0 the tunes, 1 the effects): lit if chosen, green if playing
mu_entry:
            ld (me_list), a
            ld a, c
            ld (me_n), a
            add a, a                ; y = 30 + 7 n
            add a, a
            add a, a
            sub c
            add a, 30
            ld b, a
            ld de, 8
            ld a, (me_list)
            or a
            jp z, me_x
            ld de, 128
me_x:
            ld a, UI_TEXT
            call at
            ld a, (me_list)         ; playing: green
            or a
            jp nz, me_chosen
            ld a, (mu_tune)
            dec a
            cp c
            jp nz, me_chosen
            ld a, UI_GREEN
            ld (tx_fg), a
me_chosen:
            ld a, (mu_list)         ; chosen: dark on yellow
            ld hl, me_list
            cp (hl)
            jp nz, me_text
            ld hl, mu_sel
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, (me_n)
            cp (hl)
            jp nz, me_text
            ld a, UI_BG
            ld (tx_fg), a
            ld a, UI_HI
            ld (tx_bg), a
me_text:
            ld a, (me_n)
            inc a
            cp 10
            push af
            jp nc, me_two
            call pr
            db " ", 0
me_two:
            pop af
            call print_a
            call pr
            db " ", 0
            ld a, (me_list)
            or a
            jp nz, me_effect
            ld a, (me_n)
            ld hl, tune_names
            call str_nth
            call print_str
            ret
me_effect:
            call pr
            db "Effect", 0
            ret

mu_info:
            call info_clear
            xor a
            call info
            ld a, (drv_ok)
            or a
            jp nz, mi_play
            call pr
            db "No music: LEM_GFX/DRIVER.BIN isn't there", 0
            jp mi_rate
mi_play:
            call pr
            db "Playing: ", 0
            ld a, (mu_tune)
            or a
            jp nz, mi_tune
            call pr
            db "no tune", 0
            jp mi_rate
mi_tune:
            push af
            call hi
            call pr
            db "tune ", 0
            pop af
            push af
            call print_a
            call pr
            db " ", 0
            pop af
            dec a
            ld hl, tune_names
            call str_nth
            call print_str
mi_rate:
            ld a, 1
            call info
            call pr
            db "Ticks: ", 0
            ld a, (drv_tandy)
            or a
            jp nz, mi_tandy
            call pr
            db "70.086 a second, as with the VGA display", 0
            jp mi_more
mi_tandy:
            call pr
            db "59.923 a second, as a Tandy 1000's display", 0
mi_more:
            ld a, 2
            call info
            call pr
            db "The Tandy 1000 driver (tandysnd.dat): 3 tones, noise", 0
            ld a, 3
            call info
            call pr
            db "On the Next: the tones on AY 1, the noise on AY 2", 0
            ret

mu_update:
            call mu_show_bars
            ld hl, (keys_hit)
            ld a, l
            and K_UP
            jp nz, mu_up
            ld a, l
            and K_DOWN
            jp nz, mu_down
            ld a, l
            and K_LEFT | K_RIGHT
            jp nz, mu_other
            ld a, l
            and K_ENTER
            jp nz, mu_play
            ld a, l
            and K_SPACE
            jp nz, mu_stop
            ld a, l
            and K_T
            ret z
            ld a, (drv_tandy)
            xor 1
            call set_drv_rate
            jp mu_info
mu_up:
            call mu_sel_at
            ld a, (hl)
            sub 1
            jp nc, mu_moved
            ld a, (mu_count)
            dec a
            jp mu_moved
mu_down:
            call mu_sel_at
            ld a, (hl)
            inc a
            ld b, a
            ld a, (mu_count)
            cp b
            ld a, b
            jp nz, mu_moved
            xor a
mu_moved:
            ld b, (hl)
            ld (hl), a
            ld c, b                 ; the one left, then the one chosen
            ld a, (mu_list)
            push af
            call mu_entry
            pop af
            call mu_sel_at
            ld c, (hl)
            ld a, (mu_list)
            jp mu_entry
mu_other:
            ld a, (mu_list)
            xor 1
            ld (mu_list), a
            jp mu_lists
; HL = the chosen one's place (mu_sel + mu_list), mu_count: how many in that list
mu_sel_at:
            ld a, (mu_list)
            ld hl, mu_sel
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, NUM_TUNES
            ld (mu_count), a
            ld a, (mu_list)
            or a
            ret z
            ld a, NUM_SFX
            ld (mu_count), a
            ret

; Enter: the tune (AH=2 then AH=3, as the game starts one) or the effect
; (AH=4; with no tune playing, the row's count first set to run out at the
; next tick, else the effect waits for it to wrap round, up to 4 seconds)
mu_play:
            ld a, (drv_ok)          ; (no DRIVER.BIN: nothing to play)
            or a
            ret z
            ld a, (mu_list)
            or a
            jp nz, mu_effect
            ld a, (mu_sel)
            inc a
            ld (mu_tune), a
            di
            call drv_stop
            ld a, (mu_tune)
            call drv_tune
            ei
            call mu_lists
            jp mu_info
mu_effect:
            di
            ld a, (mu_tune)
            or a
            jp nz, mp_eff
            ld a, 1
            ld (D_ROWS), a
mp_eff:
            ld a, (mu_sel + 1)
            inc a
            call drv_effect
            ei
            ret
mu_stop:
            ld a, (drv_ok)
            or a
            ret z
            di
            call drv_stop
            ei
            xor a
            ld (mu_tune), a
            call mu_lists
            jp mu_info

; the AY's four volumes (ay_shown) as bars, those that changed
mu_show_bars:
            ld b, 0
msb_bar:
            push bc
            ld hl, ay_shown
            ld a, b
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, (hl)
            ld hl, mu_bars
            ld e, b
            ld d, 0
            add hl, de
            cp (hl)
            jp z, msb_next
            ld (hl), a
            add a, a                ; its height: 8 a step
            add a, a
            add a, a
            ld (mb_h), a
            ld a, b                 ; x = 236 + 18 b
            add a, a
            ld c, a
            add a, a
            add a, a
            add a, a
            add a, c
            ld l, a
            ld h, 0
            ld de, 236
            add hl, de
            ld (mb_x), hl
            ld de, 12               ; the empty part
            ld b, 40
            ld a, 120
            ld c, a
            ld a, (mb_h)
            ld e, a
            ld a, c
            sub e
            ld c, a
            ld de, 12
            ld a, UI_DIM
            call fill_rect
            ld a, (mb_h)            ; the lit part
            or a
            jp z, msb_next
            ld c, a
            ld a, 160
            sub c
            ld b, a
            ld hl, (mb_x)
            ld de, 12
            ld a, UI_BAR
            call fill_rect
msb_next:
            pop bc
            inc b
            ld a, b
            cp 4
            jp nz, msb_bar
            ret

tune_names: db "Awesome", 0, "Beast I", 0, "Beast II", 0, "CanCan", 0, "Doggie", 0, "Lemming 1", 0
            db "Lemming 2", 0, "Lemming 3", 0, "Menace", 0, "Mountain", 0, "Ten Lemmings", 0
            db "Tim 1", 0, "Tim 2", 0, "Tim 3", 0, "Tim 4", 0, "Tim 5", 0, "Tim 6", 0, "Tim 7", 0
            db "Tim 8", 0, "Tim 9", 0, "Tim 10", 0

; ------------------------------------------------------------------ the screens' variables

cur_screen: db 0
anim_speed: db 5                    ; a frame every 5 VGA frames: the game's tick (14 a second), gameplay_mechanics.md 1
anim_last:  dw 0
lv_num:     db 0
lv_built:   db $FF                  ; what the level buffer holds: level n, 200 + special n, FFh nothing
lv_scroll:  dw 0
an_num:     db 0
an_frame:   db 0
an_pause:   db 0
an_first:   dw 0
an_frames:  db 0
an_w:       db 0
an_h:       db 0
an_planes:  db 0
an_cw:      db 0
an_ch:      db 0
an_per:     db 0
an_boxed:   db 0
an_bcol:    db 0
tr_piece:   db 0
ob_num:     db 0
ob_frame:   db 0
ob_frames:  db 0
ob_first:   dw 0
nv_tab:     dw 0
sp_num:     db 0
sp_scroll:  dw 304
mu_list:    db 0
mu_sel:     db 0, 0
mu_count:   db 0
mu_tune:    db 0                    ; the tune playing (1-21), 0 none
mu_bars:    ds 4
me_list:    db 0
me_n:       db 0
mb_h:       db 0
mb_x:       dw 0
