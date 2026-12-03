; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; game.asm: the game's own rules, ported routine by routine from VGALEMMI.EXE
; (each routine gives its address in Original_IBM/docs/disasm/vgalemmi_game.lst,
; and Original_IBM/docs/gameplay_mechanics.md says what they do). The lemming
; record is the original's (defs.asm), so the test can hold the two side by
; side, field by field, after every tick.
;
; Positions are the game's: x 0-1663, y = the row of the feet + 16. The
; terrain is the level's map (Lnnn.MAP's pages 4-36, a column of 160 bytes
; each, 51 to a page): a byte with bit 3 set is solid, as the game's colours
; 8-15 in its video memory are.

; ------------------------------------------------------------------ one tick (the game loop, 0105h)

start_seq:
            ld a, (tick)
            cp 15
            jp z, ss_15
            cp 35
            jp z, ss_35
            cp 55
            jp z, snd_level_tune
            ret c
            xor a
            ld (seq_on), a
            ret
ss_15:
            ld a, 3
            jp sfx_a
ss_35:
            ld a, $FF
            ld (open), a
            ld a, 2
            jp sfx_a

game_tick:
            ld hl, nuke_clock       ; [1FD3] (the nuke's double press)
            inc (hl)
            ld hl, tick
            inc (hl)
            call gt_body
            ld a, (seq_on)          ; then the start sequence (031Eh, at the next tick's
            or a                    ; start there, after the player's input), to tick 55:
            ret z                   ; effect 3 at tick 15, the trapdoors open at 35 with
            jp start_seq            ; effect 2, the music at 55
gt_body:
            call assign_skill       ; (the lemming found last tick)
            call release
            call update_lemmings
            ld a, (paused)
            or a
            call z, animate_objects
            call count_out
            call find_lemming
            call panel_update
            call assign_skill
            ld a, (released)        ; the end (01E7h): all out and none left, or the clock at 0:00
            ld hl, total
            cp (hl)
            jp nz, gt_clock
            ld a, (lems_out)
            or a
            jp z, gt_over
gt_clock:
            ld hl, (clock)          ; L = seconds, H = minutes
            ld a, h
            or l
            jp z, gt_over
            ld a, (paused)          ; (the clock stops while paused)
            or a
            ret nz
            ld hl, clock_div        ; one clock second = 17 ticks (0213h)
            dec (hl)
            ret nz
            ld (hl), 17
            ld hl, (clock)
            ld a, l
            sub 1
            jp nc, gt_secs
            ld a, h                 ; (minutes are one digit; 0:00 stays)
            or a
            ret z
            dec h
            ld a, 59
gt_secs:
            ld l, a
            ld (clock), hl
            ret
gt_over:
            ld a, $FF
            ld (over), a
            jp snd_stop             ; (02C3h: the sound stops)

; the lemmings still out (draw_lemmings 3634h counts them)
count_out:
            ld a, (released)
            or a
            ld c, 0
            jp z, co_done
            ld b, a
            ld hl, lem_tab + L_GONE
            ld de, LREC
co_loop:
            ld a, (hl)
            inc a
            jp z, co_gone
            inc c
co_gone:
            add hl, de
            djnz co_loop
co_done:
            ld a, c
            ld (lems_out), a
            ret

; ------------------------------------------------------------------ release (30A6h)

release:
            ld a, (paused)
            or a
            ret nz
            ld a, (open)
            or a
            ret z
            ld hl, rel_count
            dec (hl)
            ret nz
            ld a, (rel_int)
            ld (hl), a
            ld a, (total)
            ld b, a
            ld a, (released)
            cp b
            ret z
            ld d, a                 ; the record: lem_tab + n * 2Dh
            ld e, LREC
            mul d, e
            ld ix, lem_tab
            add ix, de
            push ix
            pop hl
            ld b, LREC
rl_clear:
            ld (hl), 0
            inc hl
            djnz rl_clear
            and 3                   ; drop point n & 3
            add a, a
            add a, a
            ld e, a
            ld d, 0
            ld hl, drop_pts
            add hl, de
            ld a, (hl)
            ld (ix + L_X), a
            inc hl
            ld a, (hl)
            ld (ix + L_X + 1), a
            inc hl
            ld a, (hl)
            ld (ix + L_Y), a
            inc hl
            ld a, (hl)
            ld (ix + L_Y + 1), a
            ld (ix + L_DIR), 1
            ld (ix + L_ST), ST_FALL
            ld (ix + L_FALL), 3
            ld hl, an_fall
            call lem_set
            ld hl, released
            inc (hl)
            ret

; ------------------------------------------------------------------ every lemming (update_lemmings 1F19h)

update_lemmings:
            ld a, (paused)          ; (not while paused, the nuke neither)
            or a
            ret nz
            ld a, (released)
            or a
            ret z
            ld ix, lem_tab
            ld b, a
ul_loop:
            push bc
            call ul_one
            pop bc
            ld de, LREC
            add ix, de
            djnz ul_loop
            jp nuke_step

; one lemming: the state handlers end with "jp after_move" (look at the
; trigger map, 1FE8h) or "ret" (1FEBh, not)
ul_one:
            ld a, (ix + L_GONE)
            inc a
            ret z
            ld a, (ix + L_BOMB)     ; the bomb's countdown (2E04h): nothing more this tick when it runs out
            or a
            jp z, ul_shrug
            call bomb_countdown
            ret z
ul_shrug:
            bit 7, (ix + L_FLAGS)   ; a builder's shrug (2DB5h)
            jp nz, shrugger
            ld a, (ix + L_ST)       ; the state bits, in the game's order (1F5Eh)
            ld c, a
            or (ix + L_ST + 1)
            jp z, walker
            ld b, (ix + L_ST + 1)
            bit 1, c
            jp nz, exploder         ; 0002
            bit 7, b
            jp nz, oh_no            ; 8000
            bit 2, c
            jp nz, faller           ; 0004
            bit 2, b
            jp nz, floater          ; 0400
            bit 0, c
            jp nz, splatter         ; 0001
            bit 3, c
            jp nz, jumper           ; 0008
            bit 4, c
            jp nz, digger           ; 0010
            bit 5, c
            jp nz, climber          ; 0020
            bit 6, c
            jp nz, hoister          ; 0040
            bit 7, c
            jp nz, builder          ; 0080
            bit 0, b
            jp nz, blocker          ; 0100
            bit 1, b
            jp nz, basher           ; 0200
            bit 3, b
            jp nz, miner            ; 0800
            bit 4, b
            jp nz, drowner          ; 1000
            bit 5, b
            jp nz, exiter           ; 2000
            bit 6, b
            jp nz, fried            ; 4000
            jp after_move

; gone: saved, dead or out of the level (20E2h)
lemming_gone:
            ld (ix + L_GONE), $FF
            ret

; ------------------------------------------------------------------ walking (2047h)

walker:
            ld a, (ix + L_FRAME)
            inc a
            and 7
            ld (ix + L_FRAME), a
            call x_step             ; x += direction
            bit 7, h                ; x < 16 or x >= 1664: turn round
            jp nz, wk_turn
            ld a, h
            or a
            jp nz, wk_high
            ld a, l
            cp 16
            jp c, wk_turn
            jp wk_in
wk_high:
            cp 6
            jp c, wk_in
            jp nz, wk_turn
            ld a, l
            cp $80
            jp nc, wk_turn
wk_in:
            call base_row
            call terr_px
            jp nz, wk_up
            ld c, (ix + L_Y)        ; no terrain at the feet: down onto ground 1-3 rows below
            ld b, (ix + L_Y + 1)
            inc bc
            inc de
            call terr_px
            jp nz, wk_sety
            inc bc
            inc de
            call terr_px
            jp nz, wk_sety
            inc bc
            inc de
            call terr_px
            jp nz, wk_sety
            inc bc                  ; none: falling, already 4 rows lower, distance 3
            set 2, (ix + L_ST)
            push bc
            ld hl, an_fall
            call lem_set
            pop bc
            ld (ix + L_FALL), 3
wk_sety:
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call bc_lt180
            jp nc, lemming_gone
            jp after_move
wk_up:
            ld c, (ix + L_Y)        ; terrain at the feet: the free rows above it
            ld b, (ix + L_Y + 1)
            dec de
            call terr_px
            jp z, set_y_top         ; 1-2 up: walk up
            dec bc
            dec de
            call terr_px
            jp z, set_y_top
            dec bc
            dec de
            call terr_px
            jp z, set_y_top
            dec bc
            dec de
            call terr_px
            jp z, wk_jump           ; 3-6 up: jump
            dec bc
            dec de
            call terr_px
            jp z, wk_jump
            dec bc
            dec de
            call terr_px
            jp z, wk_jump
            dec bc
            dec de
            call terr_px
            jp z, wk_jump
            bit 0, (ix + L_FLAGS)   ; a wall: climbers climb, the rest turn
            jp nz, wk_climb
wk_turn:
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
            jp after_move
wk_jump:
            set 3, (ix + L_ST)      ; 2169h
            ld (ix + L_FRAME), 8
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            dec bc
            dec bc
            jp set_y_top
wk_climb:
            ld (ix + L_FRAME), 0    ; 2179h (the flags stay)
            ld (ix + L_ANIM), A_CLIMB
            ld (ix + L_ANIM + 1), 0
            set 5, (ix + L_ST)
            ld (ix + L_OX), -8
            ld (ix + L_OX + 1), $FF
            ld (ix + L_OY), -12
            ld (ix + L_OY + 1), $FF
            ld (ix + L_2A), $FF
            ld (ix + L_NFR), 8
            jp after_move

; y = BC, but not above the top: there y = 9 - the frame's offset, and turn (2148h)
set_y_top:
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            ld l, (ix + L_OY)
            ld h, (ix + L_OY + 1)
            add hl, bc
            bit 7, h
            jp nz, sy_top
            ld a, h
            or a
            jp nz, after_move
            ld a, l
            cp 11
            jp nc, after_move
sy_top:
            ld hl, 9
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            or a
            sbc hl, de
            ld (ix + L_Y), l
            ld (ix + L_Y + 1), h
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
            res 3, (ix + L_ST)
            jp after_move

; jumping a 3-6 pixel step: up 2 rows a tick until there's room (23BFh)
jumper:
            call base_row
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            dec bc
            dec de
            call terr_px
            jp z, jp_done
            dec bc
            dec de
            call terr_px
            jp z, jp_done
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            jp set_y_top
jp_done:
            res 3, (ix + L_ST)
            ld (ix + L_FRAME), 0
            inc bc
            jp set_y_top

; ------------------------------------------------------------------ falling (21B0h)

faller:
            ld a, (ix + L_FRAME)
            inc a
            and 3
            ld (ix + L_FRAME), a
            ld a, (ix + L_FALL)     ; a floater opens the umbrella after 16 rows
            cp 17
            jp c, fl_fall
            ld a, (ix + L_FLOAT)
            or a
            jp z, fl_fall
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), ST_FLOAT >> 8
            ld (ix + L_FLT), 0
            ld (ix + L_FLT + 1), 0
            ld hl, an_float
            call lem_set
            jp after_move
fl_fall:
            call base_row           ; ground at y, y+1, y+2?
            ld c, (ix + L_Y)
            ld b, (ix + L_Y + 1)
            call terr_px
            jp nz, fl_land
            inc bc
            call bc_lt180
            jp nc, lemming_gone
            inc de
            call terr_px
            jp nz, fl_land
            inc bc
            call bc_lt180
            jp nc, lemming_gone
            inc de
            call terr_px
            jp nz, fl_land
            inc bc                  ; none: 3 rows down, and the distance counts them
            ld a, (ix + L_FALL)
            add a, 3
            ld (ix + L_FALL), a
            ld (ix + L_Y), c
            ld (ix + L_Y + 1), b
            call bc_lt180
            jp nc, lemming_gone
            jp after_move
fl_land:
            ld (ix + L_Y), c        ; landed: more than 60 rows is a splat
            ld (ix + L_Y + 1), b
            ld a, (ix + L_FALL)
            cp 61
            jp c, fl_walk
            call sfx                ; (2256h)
            db 8
            ld (ix + L_ST), ST_SPLAT
            ld (ix + L_ST + 1), 0
            ld (ix + L_DIR), 0
            ld (ix + L_BOMB), 0
            ld hl, an_splat
            call lem_set
            jp after_move
fl_walk:
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), 0
            ld hl, an_walk
            call lem_set
            jp after_move

; ------------------------------------------------------------------ the ends

; splatting: 16 frames, then gone (22DFh)
splatter:
            ld a, (ix + L_FRAME)
            inc a
            and 15
            ld (ix + L_FRAME), a
            ret nz
            ld (ix + L_GONE), $FF
            ret

; drowning: 16 frames, drifting on while there's no wall 8 px ahead (22F5h)
drowner:
            ld a, (ix + L_FRAME)
            inc a
            and 15
            ld (ix + L_FRAME), a
            jp z, lemming_gone
            ld a, (ix + L_DIR)
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            push de
            ex de, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld e, (ix + L_X)
            ld d, (ix + L_X + 1)
            add hl, de
            ld e, (ix + L_Y)        ; terrain_at (6141h): the row y - 16, unclamped
            ld d, (ix + L_Y + 1)
            ex de, hl
            ld bc, -16
            add hl, bc
            ex de, hl
            call terr_px
            pop de
            ret nz
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            add hl, de
            ld (ix + L_X), l
            ld (ix + L_X + 1), h
            ret

; exiting: 8 frames, then saved (2326h)
exiter:
            ld a, (ix + L_FRAME)
            inc a
            and 7
            ld (ix + L_FRAME), a
            ret nz
            ld hl, saved
            inc (hl)
            ld (ix + L_GONE), $FF
            ret

; fried: 14 frames, then gone (2340h)
fried:
            ld a, (ix + L_FRAME)
            inc a
            ld (ix + L_FRAME), a
            cp 14
            ret nz
            jp lemming_gone

; ------------------------------------------------------------------ the trigger map (check_trigger 2EC0h)

after_move:
            ld l, (ix + L_Y)        ; only when y < 176
            ld h, (ix + L_Y + 1)
            ld de, -176
            add hl, de
            bit 7, h
            ret z
            ld de, 176 - 16         ; the cell: ((y - 16) / 4) * 416 + x / 4
            add hl, de
            bit 7, h
            ret nz                  ; (above the level: the game reads what's before its map)
            srl h
            rr l
            srl h
            rr l
            ld d, l                 ; * 416 = * 256 + * 160
            ld e, 160
            mul d, e
            ld h, l
            ld l, 0
            add hl, de
            ld e, (ix + L_X)
            ld d, (ix + L_X + 1)
            srl d
            rr e
            srl d
            rr e
            add hl, de
            push hl
            call trig_cell
            ld (ix + L_UNDER), a
            pop hl
            ld c, a
            ld de, -$340            ; and 2 rows up, 2 cells ahead (for the basher and miner)
            add hl, de
            ld a, (ix + L_DIR)
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            add hl, de
            add hl, de
            ld a, 0
            bit 7, h
            call z, trig_cell
            ld (ix + L_AHEAD), a
            ld a, c
            and 15
            ret z
            dec a
            jp z, tr_exit
            dec a
            jp z, tr_left
            dec a
            jp z, tr_right
            dec a
            jp z, tr_trap
            dec a
            jp z, tr_water
            dec a
            jp z, tr_fire
            ret
tr_exit:                            ; 1: exit, not while falling
            bit 2, (ix + L_ST)
            ret nz
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), ST_EXIT >> 8
            call sfx                ; (2F9Ch)
            db 16
            ld hl, an_exit
            jp lem_set
tr_left:                            ; 2: a blocker's left side turns those going right
            ld a, (ix + L_DIR)
            inc a
            ret z
            jp tr_turn
tr_right:                           ; 3: its right side turns those going left
            ld a, (ix + L_DIR)
            dec a
            ret z
tr_turn:
            ld a, (ix + L_DIR)
            neg
            ld (ix + L_DIR), a
            ret
tr_trap:                            ; 4: a trap that isn't moving takes the lemming and starts
            ld a, c
            and $F0
            ld e, a
            ld d, 0
            ld hl, obj_tab + O_ANIM
            add hl, de
            bit 1, (hl)
            ret nz
            set 1, (hl)
            ld (ix + L_GONE), $FF
            ld de, O_SND - O_ANIM   ; its own sound, if any (2FE9h)
            add hl, de
            ld a, (hl)
            or a
            ret z
            jp sfx_a
tr_water:                           ; 5: drowning
            ld a, (ix + L_ST + 1)
            and ST_DROWN >> 8
            ret nz
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), ST_DROWN >> 8
            call sfx                ; (3049h)
            db 17
            ld hl, an_drown
            jp lem_set
tr_fire:                            ; 6: fried
            ld a, (ix + L_ST + 1)
            and ST_FRY >> 8
            ret nz
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), ST_FRY >> 8
            call sfx                ; (30A0h)
            db 13
            ld hl, an_fry
            jp lem_set

; A = the trigger map's cell HL (0-17055): its page in slot 0
trig_cell:
            ld a, h
            rlca
            rlca
            rlca
            and 7
            add a, MAP_TRIG
            push hl
            ld hl, win0
            cp (hl)
            jp z, tc_mapped
            ld (hl), a
            nextreg $50, a
tc_mapped:
            pop hl
            ld a, h
            and $1F
            ld h, a
            ld a, (hl)
            ret

; ------------------------------------------------------------------ the animation set-ups

; a new animation from the 6 bytes at HL: its first item (word), the
; frame's offsets x and y, frames each way, +2Ah (7Fh: left as it is);
; frame 0, and only the climber flag kept
lem_set:
            ld a, (hl)
            ld (ix + L_ANIM), a
            inc hl
            ld a, (hl)
            ld (ix + L_ANIM + 1), a
            inc hl
            ld a, (hl)
            cp $7F
            jp z, ls_oy
            ld (ix + L_OX), a
            add a, a
            sbc a, a
            ld (ix + L_OX + 1), a
ls_oy:
            inc hl
            ld a, (hl)
            cp $7F
            jp z, ls_nfr
            ld (ix + L_OY), a
            add a, a
            sbc a, a
            ld (ix + L_OY + 1), a
ls_nfr:
            inc hl
            ld a, (hl)
            ld (ix + L_NFR), a
            inc hl
            ld a, (hl)
            cp $7F
            jp z, ls_frame
            ld (ix + L_2A), a
ls_frame:
            ld (ix + L_FRAME), 0
            ld a, (ix + L_FLAGS)
            and 1
            ld (ix + L_FLAGS), a
            ret

an_walk:    dw A_WALK
            db -8, -10, 9, 0
an_fall:    dw A_FALL
            db -8, -10, 4, 0
an_float:   dw A_FLOAT
            db $7F, -16, 8, $FF
an_splat:   dw A_SPLAT
            db $7F, $7F, 0, 0
an_exit:    dw A_EXIT
            db -8, -13, 0, $FF
an_drown:   dw A_DROWN
            db -8, -10, 0, 0
an_fry:     dw A_FRY
            db -8, -14, 0, $FF

; ------------------------------------------------------------------ small helpers

; HL = x += direction
x_step:
            ld a, (ix + L_DIR)
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            add hl, de
            ld (ix + L_X), l
            ld (ix + L_X + 1), h
            ret

; DE = the row of the feet, y - 16, 0 above the level (as terrain_at_lemming
; 5DC6h); HL = x
base_row:
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -16
            add hl, de
            ex de, hl
            bit 7, d
            jp z, br_x
            ld de, 0
br_x:
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            ret

; carry if BC < 180 (signed)
bc_lt180:
            bit 7, b
            scf
            ret nz
            ld a, b
            or a
            ret nz                  ; (carry clear)
            ld a, c
            cp 180
            ret

; ------------------------------------------------------------------ the objects (animate_objects 7C0Ah)

animate_objects:
            ld ix, obj_tab
            ld b, 32
ao_loop:
            ld a, (ix + O_TYPE)
            cp $FF
            jp z, ao_next
            cp 1                    ; trapdoors wait for tick 35
            jp nz, ao_go
            ld a, (open)
            or a
            jp z, ao_next
ao_go:
            bit 1, (ix + O_ANIM)
            jp z, ao_next
            ld a, (ix + O_FRAME)
            inc a
            cp (ix + O_NFR)
            jp nz, ao_set
            xor a
            bit 0, (ix + O_ANIM)    ; one-shot (traps, trapdoors): stop
            jp z, ao_set
            res 1, (ix + O_ANIM)
ao_set:
            ld (ix + O_FRAME), a
            ld (ix + O_SHOW), a
ao_next:
            ld de, OBJ
            add ix, de
            djnz ao_loop
            ret
