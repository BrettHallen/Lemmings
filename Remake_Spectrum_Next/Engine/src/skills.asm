; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; skills.asm: the skills' state handlers, the bomb's countdown and the nuke,
; ported routine by routine from VGALEMMI.EXE as game.asm's are (the
; addresses are in Original_IBM/docs/disasm/vgalemmi_game.lst). They change
; the terrain (terrain.asm) and the trigger map (a blocker's cells) as the
; game does.

; ------------------------------------------------------------------ the bomb (2E04h)

; the countdown: Z when it has run out this tick (and nothing else moves the
; lemming this tick), NZ otherwise
bomb_countdown:
            dec (ix + L_BOMB)
            ret nz
            ld a, (ix + L_ST)       ; falling, floating, drowning or burning: it goes off now
            and $04
            jp nz, bcd_now
            ld a, (ix + L_ST + 1)
            and $54
            jp nz, bcd_now
            set 7, (ix + L_ST + 1)  ; otherwise "oh no" first (state |= 8000h)
            call sfx                ; (2E59h)
            db 5
            ld hl, an_ohno
            call lem_set
            xor a
            ret
bcd_now:
            call explode_set
            xor a
            ret

; state |= 2: the explosion's frame, 15 at +22h (0 if falling) (2E63h)
explode_set:
            call sfx                ; (2D65h, 2EADh)
            db 12
            set 1, (ix + L_ST)
            ld hl, an_explode
            call lem_set
            ld (ix + L_PART), 15
            bit 2, (ix + L_ST)
            ret z
            ld (ix + L_PART), 0
            ret

; "oh no": 16 ticks, falling up to 3 rows a tick meanwhile, then the explosion (2D0Fh)
oh_no:
            ld a, (ix + L_FRAME)
            inc a
            and 15
            ld (ix + L_FRAME), a
            jp z, explode_set
            call base_row
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            call terr_px
            jp nz, set_y
            inc bc
            inc de
            call terr_px
            jp nz, set_y
            inc bc
            inc de
            call terr_px
            jp nz, set_y
            inc bc
            ; on into set_y

; y = BC: gone at 180 or more, else the trigger map (20D6h)
set_y:
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call bc_lt180
            jp nc, lemming_gone
            jp after_move

; the explosion: frame 1 takes the terrain away (not over steel or water),
; frame 52 the lemming (2350h)
exploder:
            ld a, (ix + L_FRAME)
            inc a
            ld (ix + L_FRAME), a
            cp 52
            jp z, lemming_gone
            cp 1
            ret nz
            bit 0, (ix + L_ST + 1)  ; a blocker gives its cells back
            call nz, blocker_release
            call cell_type_here
            cp 9
            ret z
            cp 5
            ret z
            ld l, (ix + L_X)        ; the 16 x 22 mask at x - 8, from row y - 30 (5DF8h)
            ld h, (ix + L_X + 1)
            ld de, -8
            add hl, de
            push hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -30
            add hl, de
            ex de, hl
            pop hl
            ld a, (ext_masks + 8)
            jp cut_item

; ------------------------------------------------------------------ the shrug (2DB5h)

; a builder out of bricks: 8 frames, then a walker
shrugger:
            ld a, (ix + L_FRAME)
            inc a
            and 7
            ld (ix + L_FRAME), a
            ret nz
            call to_walker          ; (the shrug's flag goes with the rest)
            jp after_move

; ------------------------------------------------------------------ floating (2A6Dh)

; the frame and the drop from the table, a pair a tick; the drops of 1-3
; stop on the ground, and a floater never splats
floater:
            ld l, (ix + L_FLT)
            ld h, (ix + L_FLT + 1)
            ld a, h
            or a
            jp nz, ft_cycle
            ld a, l
            cp 16
            jp nc, ft_cycle
            ld de, flt_start
            jp ft_get
ft_cycle:
            ld a, l                 ; (the game's table goes on in this cycle)
            sub 16
            and 15
            ld de, flt_cycle
ft_get:
            inc hl
            inc hl
            ld (ix + L_FLT), l
            ld (ix + L_FLT + 1), h
            ld l, a
            ld h, 0
            add hl, de
            ld a, (hl)
            ld (ix + L_FRAME), a
            inc hl
            ld a, (hl)              ; the drop
            cp 1
            jp z, ft_down
            cp 2
            jp z, ft_down
            cp 3
            jp z, ft_down
            ld e, a                 ; -1, 0: moved without a look
            add a, a
            sbc a, a
            ld d, a
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            add hl, de
            ld b, h
            ld c, l
            jp ft_set
ft_down:
            push af
            call base_row
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            pop af
ft_loop:
            push af
            call terr_px
            jp nz, ft_land
            pop af
            inc bc
            inc de
            dec a
            jp nz, ft_loop
ft_set:
            jp set_y
ft_land:
            pop af
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call to_walker
            jp after_move

flt_start:  db 1, 3, 2, 3, 3, 3, 5, 3, 5, -1, 5, 0, 5, 1, 5, 1
flt_cycle:  db 5, 2, 6, 2, 7, 2, 7, 2, 6, 2, 5, 2, 4, 2, 4, 2

; ------------------------------------------------------------------ digging (23F3h)

; a row of 9 pixels every 8 ticks, the lemming a row lower each time
digger:
            ld a, (ix + L_FRAME)
            cp $11
            jp z, dg_first
            inc a
            and 15
            ld (ix + L_FRAME), a
            jp z, dg_dig
            cp 8
            ret nz
dg_dig:
            call base_row           ; the row of the feet (as it was)
            push de
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            inc bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call bc_lt180
            pop de
            jp nc, lemming_gone
            call dig_x              ; x - 4 .. x + 4
            ld b, 9
            call erase_run
            jp z, dg_fall
            call cell_type_here     ; steel under it now: a walker again
            cp 9
            jp nz, after_move
            call sfx                ; ("can't", 24CBh)
            db 10
            call to_walker
            jp after_move
dg_fall:
            ld a, (ix + L_ST)       ; nothing was there: falling
            and $EF
            or 4
            ld (ix + L_ST), a
            call to_faller
            jp after_move
dg_first:                           ; just given the skill: the two rows above first
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -18
            add hl, de
            bit 7, h
            jp z, dg_fr
            ld hl, 0
dg_fr:
            ex de, hl
            call dig_x
            push hl
            push de
            ld b, 9
            call erase_run
            pop de
            pop hl
            inc de
            ld b, 9
            call erase_run
            ld (ix + L_FRAME), 0
            jp dg_dig

; HL = x + the frame's offset + 4 (the digger's first pixel)
dig_x:
            push de
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            ld de, 4
            add hl, de
            pop de
            ret

; ------------------------------------------------------------------ climbing (254Fh)

; frames 4-7: a row up, falling off backwards at the top or under an
; overhang; frames 0-3: over the top when the wall ends
climber:
            ld a, (ix + L_FRAME)
            inc a
            and 7
            ld (ix + L_FRAME), a
            cp 4
            jp c, cl_low
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            dec bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            ld l, (ix + L_OY)       ; y + its offset 10 or less (unsigned): the top
            ld h, (ix + L_OY + 1)
            add hl, bc
            ld a, h
            or a
            jp nz, cl_head
            ld a, l
            cp 11
            jp c, cl_back
cl_head:
            call base_row           ; terrain 8 rows up, a pixel back?
            ex de, hl
            ld bc, -8
            add hl, bc
            ex de, hl
            push de
            call dir_de
            or a
            sbc hl, de
            pop de
            call terr_px
            jp z, after_move
cl_back:
            ld a, (ix + L_ST)       ; falling, turned round, 2 pixels back
            and $DF
            or 4
            ld (ix + L_ST), a
            call to_faller
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
            call dir_de
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            add hl, de
            add hl, de
            ld (ix + L_X), l
            ld (ix + L_X + 1), h
            jp after_move
cl_low:
            ld e, a                 ; is the wall still there, 7 + frame rows up?
            ld d, 0
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            or a
            sbc hl, de
            ld de, -7 - 16
            add hl, de
            bit 7, h
            jp z, cl_row
            ld hl, 0
cl_row:
            ex de, hl
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            call terr_px
            jp nz, after_move
            ld a, (ix + L_FRAME)    ; no: hoisting, y + 2 - frame
            ld e, a
            ld d, 0
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            inc hl
            inc hl
            or a
            sbc hl, de
            push hl
            ld a, (ix + L_ST)
            and $DF
            or $40
            ld (ix + L_ST), a
            ld hl, an_hoist
            call lem_set
            pop bc
            jp set_y_top

; ------------------------------------------------------------------ hoisting (2637h)

; 2 rows up on frames 1-4, a walker after 8
hoister:
            ld a, (ix + L_FRAME)
            inc a
            and 7
            ld (ix + L_FRAME), a
            jp z, ho_walk
            cp 5
            ret nc
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            dec bc
            dec bc
            jp set_y_top
ho_walk:
            call to_walker
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            jp set_y_top

; ------------------------------------------------------------------ building (2693h)

; 16 frames a brick: the brick on frame 9, a step up and on on frame 0
builder:
            ld a, (ix + L_FRAME)
            inc a
            and 15
            ld (ix + L_FRAME), a
            jp z, bd_step
            cp 10                   ; frame 10 with 3 bricks or fewer left: a click (26A2h)
            jp nz, bd_9
            ld a, (ix + L_BRICKS)
            cp 4
            jp nc, after_move
            call sfx
            db 18
            jp after_move
bd_9:
            cp 9
            jp nz, after_move
            ld l, (ix + L_X)        ; the brick: 6 pixels from x (x - 4 facing left), row y - 17 (5F0Fh)
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            ld de, 8
            add hl, de
            bit 7, (ix + L_DIR)
            jp z, bd_bx
            ld de, -4
            add hl, de
bd_bx:
            push hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -17
            add hl, de
            bit 7, h
            jp z, bd_by
            ld hl, 0
bd_by:
            ex de, hl
            pop hl
            jp brick_run
bd_step:
            call x_step             ; x += direction, y - 1
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            dec bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call x_out17
            jp c, bd_turn
            call base_row           ; the head would hit terrain: stop
            dec de
            call terr_px
            jp nz, bd_turn
            call x_step             ; and again
            call base_row
            dec de
            call terr_px
            jp nz, bd_turn
            dec (ix + L_BRICKS)
            jp z, bd_shrug
            call base_row           ; terrain 9 rows up, 2 pixels on: stop
            ex de, hl
            ld bc, -9
            add hl, bc
            ex de, hl
            push de
            call dir_de
            add hl, de
            add hl, de
            pop de
            call terr_px
            jp nz, bd_turn
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            call x_out17
            jp c, bd_turn
            ld l, (ix + L_Y)        ; at the top of the level: stop, facing on
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            bit 7, h
            jp nz, bd_stop
            ld a, h
            or a
            jp nz, after_move
            ld a, l
            cp 11
            jp nc, after_move
            jp bd_stop
bd_turn:
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
bd_stop:
            call to_walker
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            jp set_y_top
bd_shrug:
            ld (ix + L_ST), 0       ; out of bricks: a shrug for 8 ticks
            ld (ix + L_ST + 1), 0
            ld hl, an_shrug
            call lem_set
            set 7, (ix + L_FLAGS)
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            jp set_y_top

; ------------------------------------------------------------------ blocking (27E8h)

; standing; a walker again when the ground goes, and the cells given back
blocker:
            ld a, (ix + L_FRAME)
            inc a
            and 15
            ld (ix + L_FRAME), a
            call base_row
            call terr_px
            ret nz
            call to_walker
            jp blocker_release

; the 3 x 3 trigger cells from (x - 4, y - 22) back as they were (283Bh)
blocker_release:
            call blk_base
            ret c
            push ix
            pop de
            ld a, e
            add a, L_CELLS
            ld e, a
            adc a, d
            sub e
            ld d, a
            ld b, 3
brl_row:
            push bc
            push hl
            ld b, 3
brl_cell:
            push hl
            call trig_addr
            jp c, brl_out
            ld a, (de)
            ld (hl), a
brl_out:
            pop hl
            inc hl
            inc de
            djnz brl_cell
            pop hl
            ld bc, 416
            add hl, bc
            pop bc
            djnz brl_row
            ret

; HL = the blocker's first cell (x - 4, y - 6): carry if it has none
blk_base:
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -6
            add hl, de
            ex de, hl
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld bc, -4
            add hl, bc
            jp cell_xy

; carry if any of the 9 cells from HL is another blocker's (2, 0Ah, 3) (3348h)
blocker_check:
            ld b, 3
bk_row:
            push bc
            push hl
            ld b, 3
bk_cell:
            push hl
            call trig_addr
            ld a, 0
            jp c, bk_val
            ld a, (hl)
bk_val:
            pop hl
            cp 2
            jp z, bk_no
            cp $0A
            jp z, bk_no
            cp 3
            jp z, bk_no
            inc hl
            djnz bk_cell
            pop hl
            ld de, 416
            add hl, de
            pop bc
            djnz bk_row
            or a
            ret
bk_no:
            pop hl
            pop bc
            scf
            ret

; the 9 cells from HL kept in the record and made 2, 0Ah, 3 a row (3422h)
blocker_take:
            push ix
            pop de
            ld a, e
            add a, L_CELLS
            ld e, a
            adc a, d
            sub e
            ld d, a
            ld b, 3
bt_row:
            push bc
            push hl
            ld b, 3
bt_cell:
            push hl
            call trig_addr
            jp c, bt_out
            ld a, (hl)
            ld (de), a
            ld a, b                 ; 2 on the left, 0Ah in the middle, 3 on the right
            cp 3
            ld a, 2
            jp z, bt_put
            ld a, b
            cp 2
            ld a, $0A
            jp z, bt_put
            ld a, 3
bt_put:
            ld (hl), a
            jp bt_next
bt_out:
            xor a
            ld (de), a
bt_next:
            pop hl
            inc hl
            inc de
            djnz bt_cell
            pop hl
            ld bc, 416
            add hl, bc
            pop bc
            djnz bt_row
            ret

; ------------------------------------------------------------------ bashing (287Dh)

; 32 frames, two strokes: the mask on frames 2-5 of each, 5 pixels on in
; frames 11-15; after the first stroke's cut, nothing 8-11 pixels ahead
; at y - 22 ends it
basher:
            ld a, (ix + L_FRAME)
            inc a
            and 31
            ld (ix + L_FRAME), a
            and 15
            cp 11
            jp nc, bs_move
            cp 2
            ret c
            cp 6
            ret nc
            sub 2
            call cut_bash
            ld a, (ix + L_FRAME)
            cp 5
            ret nz
            call dir_de             ; x + 8 * direction ...
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ex de, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, de
            push hl
            ld l, (ix + L_Y)        ; ... row y - 22 (terrain_at 6141h: not clamped)
            ld h, (ix + L_Y + 1)
            ld de, -22
            add hl, de
            ex de, hl
            pop hl
            call dir_bc
            ld a, 4
bs_look:
            push af
            call terr_px
            jp nz, bs_some
            add hl, bc
            pop af
            dec a
            jp nz, bs_look
            jp to_walker            ; nothing to bash
bs_some:
            pop af
            ret
bs_move:
            call x_step
            call x_out
            jp c, bs_turn
            call base_row           ; ground within 3 rows, or falling
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            call terr_px
            jp nz, bs_ahead
            inc bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            inc de
            call terr_px
            jp nz, bs_ahead
            inc bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            inc de
            call terr_px
            jp nz, bs_ahead
            inc bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            set 2, (ix + L_ST)
            call to_faller
            res 1, (ix + L_ST + 1)
            jp after_move
bs_ahead:                           ; the cell 2 up and 2 ahead: steel, or one-way against it
            call cell_here
            jp c, bs_none
            ld de, -$340
            add hl, de
            call dir_de
            add hl, de
            add hl, de
            or a
            call cell_type
            jp one_way
bs_none:
            xor a
            jp one_way
bs_turn:
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
            call to_walker
            jp after_move

; A = a trigger cell (0-15) ahead: steel turns the lemming round, one-way 7
; (to the left) a lemming going right, one-way 8 (to the right) one going
; left; then the trigger map
one_way:
            cp 9
            jp z, ow_steel
            cp 7
            jp nz, ow_8
            bit 7, (ix + L_DIR)
            jp z, bs_turn
            jp after_move
ow_steel:
            call sfx                ; ("can't", 2A65h, 2D08h)
            db 10
            jp bs_turn
ow_8:
            cp 8
            jp nz, after_move
            bit 7, (ix + L_DIR)
            jp nz, bs_turn
            jp after_move

; ------------------------------------------------------------------ mining (2B35h)

; 24 frames: the mask on frames 1-2, a row down on 0, 2 pixels on (and a
; row down) on frame 3, 2 more on frame 15
miner:
            ld a, (ix + L_FRAME)
            inc a
            cp 24
            jp nz, mn_f
            xor a
mn_f:
            ld (ix + L_FRAME), a
            or a
            jp z, mn_down
            cp 15
            jp z, mn_on
            cp 3
            jp z, mn_on
            ret nc
            dec a
            jp cut_mine
mn_down:
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            inc bc
            jp set_y
mn_on:
            call x_step
            call x_out
            jp c, bs_turn
            call x_step
            call x_out
            jp c, bs_turn
            ld a, (ix + L_FRAME)
            cp 3
            jp nz, mn_look
            ld c, (ix + L_Y)        ; frame 3: a row down too
            ld b, (ix + L_Y + 1)
            inc bc
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call bc_lt180
            jp nc, lemming_gone
mn_look:
            call base_row
            call terr_px
            jp nz, mn_ground
            set 2, (ix + L_ST)      ; no ground: falling
            call to_faller
            res 3, (ix + L_ST + 1)
            jp after_move
mn_ground:                          ; the cell it's in: steel, one-way (8 turns either way)
            call cell_type_here
            cp 8
            jp z, bs_turn
            jp one_way

; ------------------------------------------------------------------ the nuke (1FF8h)

; one more lemming gets a bomb each tick, in order
nuke_step:
            ld a, (nuke)
            or a
            ret z
ns_next:
            ld a, (nuke_idx)
            ld hl, released
            cp (hl)
            jp z, ns_end
            ld d, a
            ld e, LREC
            mul d, e
            ld ix, lem_tab
            add ix, de
            ld a, (ix + L_BOMB)
            or a
            jp nz, ns_done
            ld a, (ix + L_GONE)     ; (the gone don't count as this tick's)
            inc a
            jp nz, ns_here
            ld hl, nuke_idx
            inc (hl)
            jp ns_next
ns_here:
            ld a, (ix + L_ST)
            and 3
            jp nz, ns_done
            ld (ix + L_BOMB), 79
ns_done:
            ld hl, nuke_idx
            inc (hl)
            ret
ns_end:
            xor a
            ld (nuke), a
            ret

; ------------------------------------------------------------------ helpers

; a walker: state 0, the walking frames (the flags but the climber's cleared)
to_walker:
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), 0
            ld hl, an_walk
            jp lem_set

; the falling frames, fall distance 3 (the state is the caller's)
to_faller:
            ld hl, an_fall
            call lem_set
            ld (ix + L_FALL), 3
            ret

; DE = the direction (+1 / -1)
dir_de:
            ld a, (ix + L_DIR)
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            ret

; BC = the direction
dir_bc:
            ld a, (ix + L_DIR)
            ld c, a
            add a, a
            sbc a, a
            ld b, a
            ret

; carry if x = HL is outside 16-1663 (x_out17: outside 17-1663) (C changes)
x_out:
            ld c, 16
            jp xo_go
x_out17:
            ld c, 17
xo_go:
            bit 7, h
            jp nz, xo_yes
            ld a, h
            or a
            jp z, xo_low
            cp 6
            jp c, xo_no
            jp nz, xo_yes
            ld a, l
            cp $80
            ccf
            ret
xo_low:
            ld a, l
            cp c
            ret
xo_no:
            or a
            ret
xo_yes:
            scf
            ret

; the bash mask's frame A (0-3) at (x + its offset, y + its offset - 16) (5FACh)
cut_bash:
            ld e, a
            ld a, (ext_masks)       ; bash right, or left
            bit 7, (ix + L_DIR)
            jp z, cb_r
            ld a, (ext_masks + 2)
cb_r:
            add a, e
            push af
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            push hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            ld de, -16
            add hl, de
            ex de, hl
            pop hl
            pop af
            jp cut_item

; the mine mask's frame A (0-1), a row lower and a pixel on in frame 2 (606Bh)
cut_mine:
            ld e, a
            ld a, (ext_masks + 4)   ; mine right, or left
            bit 7, (ix + L_DIR)
            jp z, cmn_r
            ld a, (ext_masks + 6)
cmn_r:
            add a, e
            push af
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            ld a, (ix + L_FRAME)
            cp 2
            jp nz, cm_xy
            inc bc
            call dir_de
            add hl, de
cm_xy:
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            push hl
            ld l, (ix + L_OY)
            ld h, (ix + L_OY + 1)
            add hl, bc
            ld de, -16
            add hl, de
            ex de, hl
            pop hl
            pop af
            jp cut_item

; ------------------------------------------------------------------ the trigger map's cells

; HL = the cell at the lemming's (x, y): carry if there's none
cell_here:
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ld e, (ix + L_Y)
            ld d, (ix + L_Y + 1)
            ; on into cell_xy

; HL = the cell at x = HL, y = DE: ((y - 16) / 4) * 416 + x / 4; carry if none
cell_xy:
            push hl
            ld hl, -16
            add hl, de
            bit 7, h
            jp nz, cx_none
            srl h
            rr l
            srl h
            rr l
            ld a, h
            or a
            jp nz, cx_none
            ld a, l
            cp 41
            jp nc, cx_none
            ld d, l
            ld e, 160
            mul d, e
            ld h, l
            ld l, 0
            add hl, de
            pop de
            srl d
            rr e
            srl d
            rr e
            add hl, de
            or a
            ret
cx_none:
            pop hl
            scf
            ret

; A = the cell's effect (0-15) at the lemming (0 where there's none)
cell_type_here:
            call cell_here
            ; on into cell_type

; A = cell HL's effect (0-15), 0 if carry or outside the map
cell_type:
            jp c, ct_none
            call trig_addr
            jp c, ct_none
            ld a, (hl)
            and 15
            ret
ct_none:
            xor a
            ret

; HL = cell HL's address, its page in slot 0: carry if it's outside the map (A changes)
trig_addr:
            push de
            ld de, -17056
            push hl
            add hl, de
            pop hl
            pop de
            ret c
            ld a, h
            rlca
            rlca
            rlca
            and 7
            add a, MAP_TRIG
            push hl
            ld hl, win0
            cp (hl)
            jp z, tra_mapped
            ld (hl), a
            nextreg $50, a
tra_mapped:
            pop hl
            ld a, h
            and $1F
            ld h, a
            or a
            ret

; ------------------------------------------------------------------ the animations

an_dig:     dw A_DIG
            db -8, -12, 0, $FF
an_build:   dw A_BUILD
            db -8, -13, 16, $FF
an_block:   dw A_BLOCK
            db -8, -10, 0, 0
an_bash:    dw A_BASH
            db -8, -10, 32, $FF
an_mine:    dw A_MINE
            db -8, -13, 24, $FF
an_ohno:    dw A_OHNO
            db -8, -10, 0, 0
an_explode: dw A_EXPLODE
            db -16, -25, 0, 0
an_shrug:   dw A_SHRUG
            db -8, -10, 8, 0
an_hoist:   dw A_HOIST
            db $7F, $7F, 8, $7F
