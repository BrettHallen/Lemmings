; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; control.asm: the player's part, as the original's: the keys and the panel
; (handle_input 3E6Fh, which the game runs every frame), the lemming under
; the cursor (3CDEh), giving it the skill (assign_skill 3150h, twice a
; tick), and the panel's numbers, the selected skill and the minimap
; (update_panel 3AC8h), and the status line.
;
; The original's mouse position (DS:0010, DS:0012) is the cursor's + 8 (its
; hot spot is 8 pixels up and left of that, on the screen): mx = cur_x + 8,
; my = the row on the game's screen + 8, the game's screen being Layer 2's
; rows from VIEW_TOP.
;
; Keys: 1-8 the skills (as F3-F10), Z and X the skill before and after,
; 9 and 0 the release rate down and up (F1, F2), H pause, K the nuke (twice,
; quickly). Fire (Space, M, Enter, a joystick's, the mouse's left button)
; gives the skill or presses the panel's button; Symbol Shift (or the
; mouse's right button) keeps to lemmings doing nothing special, and makes
; the cursor and the scrolling faster.

; ------------------------------------------------------------------ every frame (3E6Fh)

handle_input:
            ld hl, (cur_x)          ; the original's mouse
            ld de, 8
            add hl, de
            ld (mx), hl
            ld a, (cur_y)
            ld l, a
            ld h, 0
            ld de, 8 - VIEW_TOP
            add hl, de
            ld (my), hl
            ld a, (mouse_btn)       ; the buttons: bit 0 left, bit 1 right
            ld b, a
            ld a, (keys_held)
            and K_FIRE
            jp z, hi_nofire
            set 0, b
hi_nofire:
            ld a, (keys_held)
            and K_FAST
            jp z, hi_nofast
            set 1, b
hi_nofast:
            ld a, b
            ld (btns), a
            ld a, (keys2_held + 1)  ; 9, 0: the release rate (held)
            bit 0, a
            call nz, rr_down
            ld a, (keys2_held + 1)
            bit 1, a
            call nz, rr_up
            ld a, (keys2_hit + 1)
            bit 4, a                ; H: pause
            call nz, pause_key
            ld a, (keys2_hit + 1)
            bit 5, a                ; K: nuke
            call nz, nuke_key
            ld a, (keys2_hit + 1)   ; Z, X: the skill before, after (4085h)
            bit 2, a
            call nz, skill_prev
            ld a, (keys2_hit + 1)
            bit 3, a
            call nz, skill_next
            ld a, (keys2_hit)       ; 1-8: a skill
            or a
            jp z, hi_mouse
            ld c, 2
hi_digit:
            rrca
            jp c, hi_sel
            inc c
            jp hi_digit
hi_sel:
            ld a, c
            call skill_select
hi_mouse:
            ld a, (btns)            ; the left button on the panel
            and 1
            jp nz, hi_down
            xor a
            ld (latch62), a
            ret
hi_down:
            ld hl, (my)
            ld de, 8 - 192
            add hl, de
            bit 7, h
            jp nz, hi_latch
            ld hl, (mx)
            ld de, -8
            add hl, de              ; HL = x on the screen
            ld de, -$D0
            add hl, de
            jp c, hi_map            ; 208 or more: the minimap
            ld de, $D0
            add hl, de
            ld a, (c84)             ; (not while the selection's being shown)
            or a
            jp nz, hi_latch
            ld a, l                 ; the button: x / 16
            srl h
            rra
            srl h
            rra
            srl h
            rra
            srl h
            rra
            cp 2
            jp nc, hi_button
            ld b, a                 ; 0, 1: release rate (held; not while paused)
            ld a, (paused)
            or a
            ret nz
            ld a, b
            or a
            jp z, hi_rrd
            call rr_up
            jp hi_latch
hi_rrd:
            call rr_down
            jp hi_latch
hi_button:
            ld b, a
            ld a, (latch62)
            or a
            jp nz, hi_latch
            ld a, $FF
            ld (latch62), a
            ld a, b
            cp 10
            jp z, pause_key
            cp 11
            jp z, nuke_key
            ret nc
            ld c, a
            ld a, (paused)
            or a
            ret nz
            ld a, c
            jp skill_select
hi_map:                             ; the minimap: the view there (the next tick)
            ld a, $FF
            ld (latch62), a
            ld de, $D0 - $DA        ; x - 218, 0-79, * 16 + 16
            add hl, de
            bit 7, h
            jp z, hi_m0
            ld hl, 0
hi_m0:
            ld de, 79
            call smin
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, 16
            add hl, de
            ld (scroll_to), hl
            ret
hi_latch:
            ld a, $FF
            ld (latch62), a
            ret

; the skill A (2-9), when the last change has been shown (3F5Ch)
skill_select:
            ld b, a
            ld a, (c84)
            or a
            ret nz
            ld a, b
            ld (sel_skill), a
            ld a, 1                 ; (3F77h)
            jp sfx_a

skill_prev:
            ld a, (c84)
            or a
            ret nz
            ld hl, sel_skill
            dec (hl)
            ld a, (hl)
            cp 1
            ret nz
            ld (hl), 9
            ret

skill_next:
            ld a, (c84)
            or a
            ret nz
            ld hl, sel_skill
            inc (hl)
            ld a, (hl)
            cp 10
            ret nz
            ld (hl), 2
            ret

; the release rate up to 99, down to the level's own: one change each time
; the panel has shown the last (403Dh, 4068h)
rr_up:
            ld a, (c69)
            or a
            ret nz
            ld a, (rel_rate)
            cp 99
            ret z
            inc a
            ld (rel_rate), a
            jp rr_interval
rr_down:
            ld a, (c69)
            or a
            ret nz
            ld a, (rel_rate_min)
            ld b, a
            ld a, (rel_rate)
            cp b
            ret z
            dec a
            ld (rel_rate), a
            jp rr_interval

; pause, at most every 2 ticks (4018h)
pause_key:
            ld a, (pause_tick)
            ld b, a
            ld a, (tick)
            sub b
            cp 2
            ret c
            ld a, (tick)
            ld (pause_tick), a
            ld a, (paused)
            cpl
            ld (paused), a
            ret

; the nuke: two presses no more than 5 ticks apart, not while paused (3FEFh)
nuke_key:
            ld a, (paused)
            or a
            ret nz
            ld a, (nuke_last)
            ld b, a
            ld a, (nuke_clock)
            ld (nuke_last), a
            sub b
            jp m, nk_go             ; (signed, as the original's)
            cp 6
            ret nc
nk_go:
            ld a, $FF
            ld (nuke), a
            ld a, (released)        ; (no more come out)
            ld (total), a
            ret

; ------------------------------------------------------------------ the lemming under the cursor (3CDEh)

find_lemming:
            ld a, (released)
            or a
            ret z
            ld hl, st_text          ; the status line's name: blank
            ld b, 11
fl_blank:
            ld (hl), ' '
            inc hl
            djnz fl_blank
            xor a
            ld (under_n), a
            ld (name_on), a
            dec a
            ld (sel_idx), a
            ld (busy_idx), a
            ld (free_idx), a
            ld hl, (scroll)         ; the point: (scroll - 16 + mx, my + 8)
            ld de, -16
            add hl, de
            ld de, (mx)
            add hl, de
            ld (fl_px), hl
            ld hl, (my)
            ld de, 8
            add hl, de
            ld (fl_py), hl
            ld ix, lem_tab
            ld a, (released)
            ld b, a
            ld c, 0
fl_loop:
            push bc
            ld a, (ix + L_GONE)
            inc a
            jp z, fl_next
            ld l, (ix + L_X)        ; the box: from (max(x + ox - 4, 0), max(y + oy - 1, 0)) ...
            ld h, (ix + L_X + 1)
            ld e, (ix + L_OX)
            ld d, (ix + L_OX + 1)
            add hl, de
            ld de, -4
            add hl, de
            bit 7, h
            jp z, fl_x0
            ld hl, 0
fl_x0:
            ld (fl_bx), hl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            dec hl
            bit 7, h
            jp z, fl_y0
            ld hl, 0
fl_y0:
            ld (fl_by), hl
            ld hl, (fl_px)          ; px >= x0, py >= y0
            ld de, (fl_bx)
            call scmp
            jp m, fl_next
            ld hl, (fl_py)
            ld de, (fl_by)
            call scmp
            jp m, fl_next
            ld hl, (fl_bx)          ; ... to (x0 + 12, y0 + 12): 680h or more is D0h, B0h at most
            ld de, 12
            add hl, de
            push hl
            ld de, $680
            call scmp
            pop hl
            jp m, fl_x1
            ld hl, $D0
fl_x1:
            ex de, hl
            ld hl, (fl_px)
            call scmp
            jp z, fl_y1
            jp p, fl_next
fl_y1:
            ld hl, (fl_by)
            ld de, 12
            add hl, de
            push hl
            ld de, $B0
            call scmp
            pop hl
            jp m, fl_y2
            ld hl, $B0
fl_y2:
            ex de, hl
            ld hl, (fl_py)
            call scmp
            jp z, fl_hit
            jp p, fl_next
fl_hit:
            pop bc                  ; (C = its number)
            push bc
            bit 7, (ix + L_FLAGS)   ; busy (shrugging, or one of 8B90h) or not
            jp nz, fl_busy
            ld a, (ix + L_ST)
            and $90
            jp nz, fl_busy
            ld a, (ix + L_ST + 1)
            and $8B
            jp nz, fl_busy
            ld a, c
            ld (free_idx), a
            ld (free_ptr), ix
            jp fl_count
fl_busy:
            ld a, c
            ld (busy_idx), a
            ld (busy_ptr), ix
fl_count:
            ld hl, under_n
            inc (hl)
fl_next:
            ld de, LREC
            add ix, de
            pop bc
            inc c
            dec b
            jp nz, fl_loop
            ld a, (btns)            ; the right button: only one doing nothing special
            and 2
            jp nz, fl_free
            ld a, (busy_idx)        ; otherwise a busy one first
            cp $FF
            jp z, fl_free
            ld (sel_idx), a
            ld hl, (busy_ptr)
            ld (cand), hl
            jp fl_chosen
fl_free:
            ld a, (free_idx)
            ld (sel_idx), a
            ld hl, (free_ptr)       ; (the last one found, even if none is now)
            ld (cand), hl
fl_chosen:
            ld a, (sel_idx)
            cp $FF
            ret z
            ld a, $FF
            ld (name_on), a
            ld ix, (cand)           ; its name (CLIMBER ... WALKER) and how many there are
            ld hl, nm_builder
            bit 7, (ix + L_FLAGS)
            jp nz, fl_name
            bit 0, (ix + L_FLAGS)
            jp z, fl_nclimb
            ld hl, nm_climber
            ld a, (ix + L_FLOAT)
            or a
            jp z, fl_name
            ld hl, nm_athlete
            jp fl_name
fl_nclimb:
            ld hl, nm_floater
            ld a, (ix + L_FLOAT)
            or a
            jp nz, fl_name
            ld hl, nm_blocker
            bit 0, (ix + L_ST + 1)
            jp nz, fl_name
            ld hl, nm_builder
            bit 7, (ix + L_ST)
            jp nz, fl_name
            ld hl, nm_basher
            bit 1, (ix + L_ST + 1)
            jp nz, fl_name
            ld hl, nm_miner
            bit 3, (ix + L_ST + 1)
            jp nz, fl_name
            ld hl, nm_digger
            bit 4, (ix + L_ST)
            jp nz, fl_name
            ld hl, nm_faller
            bit 2, (ix + L_ST)
            jp nz, fl_name
            ld hl, nm_walker
fl_name:
            ld de, st_text
            ld bc, 7
            ldir
            ld hl, st_text + 8
            ld a, (under_n)
            jp st_num

nm_climber: db "CLIMBER"
nm_floater: db "FLOATER"
nm_blocker: db "BLOCKER"
nm_builder: db "BUILDER"
nm_basher:  db "BASHER "
nm_miner:   db "MINER  "
nm_digger:  db "DIGGER "
nm_walker:  db "WALKER "
nm_faller:  db "FALLER "
nm_athlete: db "ATHLETE"

; the sign of HL - DE (signed): M if less, Z if equal, P (NZ) if more
scmp:
            push hl
            or a
            sbc hl, de
            jp z, sc_eq
            jp m, sc_lt
            ld a, 1                 ; (the values are small: no overflow)
            or a
            pop hl
            ret
sc_lt:
            ld a, $80
            or a
            pop hl
            ret
sc_eq:
            pop hl
            ret

; ------------------------------------------------------------------ giving the skill (3150h)

assign_skill:
            ld a, (paused)
            or a
            ret nz
            ld a, (under_n)
            or a
            ret z
            ld a, (btns)            ; the left button, once a press
            and 1
            jp z, as_up
            ld a, (latch61)
            or a
            ret nz
            ld a, $FF
            ld (latch61), a
            ld ix, (cand)
            ld a, (sel_skill)
            cp 2
            jp z, as_climber
            cp 3
            jp z, as_floater
            cp 4
            jp z, as_bomber
            cp 5
            jp z, as_blocker
            cp 6
            jp z, as_builder
            cp 7
            jp z, as_basher
            cp 8
            jp z, as_miner
            cp 9
            jp z, as_digger
            ret
as_up:
            xor a
            ld (latch61), a
            ret

; one fewer of skill A (2-9), and its number shown again
as_used:
            call sfx                ; (31E5h: every skill given)
            db 4
            sub 2
            ld e, a
            ld d, 0
            ld hl, skills
            add hl, de
            dec (hl)
            ld hl, pan_c + 2
            add hl, de
            ld (hl), 0
            ret

as_climber:
            ld a, (skills)
            or a
            ret z
            bit 0, (ix + L_FLAGS)
            ret nz
            ld a, (ix + L_ST)
            and 3
            ret nz
            bit 0, (ix + L_ST + 1)
            ret nz
            ld hl, skills
            dec (hl)
            ld (ix + L_FLAGS), 1
            ld a, 4                 ; (31E5h)
            jp sfx_a

as_floater:
            ld a, (skills + 1)
            or a
            ret z
            ld a, (ix + L_FLOAT)
            or a
            ret nz
            ld a, (ix + L_ST)
            and 3
            ret nz
            bit 0, (ix + L_ST + 1)
            ret nz
            ld (ix + L_FLOAT), $FF
            ld a, 3
            jp as_used

as_bomber:
            ld a, (skills + 2)
            or a
            ret z
            ld a, (ix + L_BOMB)
            or a
            ret nz
            ld a, (ix + L_ST)
            and 3
            ret nz
            ld a, (ix + L_ST + 1)
            and $C0
            ret nz
            ld a, 4
            call as_used
            ld (ix + L_BOMB), 79
            ret

as_blocker:
            ld a, (skills + 3)
            or a
            ret z
            ld a, (ix + L_ST)
            and $6F
            ret nz
            ld a, (ix + L_ST + 1)
            and $F5
            ret nz
            call blk_base           ; not over another blocker's cells
            ld a, 0
            jp c, ab_none
            push hl
            call blocker_check
            pop hl
            ret c
            ld a, 1
ab_none:
            push af
            push hl
            ld a, 5
            call as_used
            ld (ix + L_ST), 0
            ld (ix + L_ST + 1), 1
            ld hl, an_block
            call lem_set
            pop hl
            pop af
            or a
            ret z
            jp blocker_take

as_builder:
            ld a, (skills + 4)
            or a
            ret z
            ld l, (ix + L_Y)        ; not at the top of the level (y + oy 10 or less, unsigned)
            ld h, (ix + L_Y + 1)
            ld e, (ix + L_OY)
            ld d, (ix + L_OY + 1)
            add hl, de
            ld a, h
            or a
            jp nz, abd_ok
            ld a, l
            cp 11
            ret c
abd_ok:
            ld bc, $F5EF
            call as_state           ; (or the other one)
            ret c
            ld a, 6
            call as_used
            ld (ix + L_ST), $80
            ld (ix + L_ST + 1), 0
            ld hl, an_build
            call lem_set
            ld (ix + L_BRICKS), 12
            ret

as_basher:
            ld a, (skills + 5)
            or a
            ret z
            ld bc, $F76F
            call as_state
            ret c
            call as_ahead
            ret c
            ld a, 7
            call as_used
            ld a, (ix + L_ST)
            and $6F
            ld (ix + L_ST), a
            ld a, (ix + L_ST + 1)
            and $F5
            or $02
            ld (ix + L_ST + 1), a
            ld hl, an_bash
            jp lem_set

as_miner:
            ld a, (skills + 6)
            or a
            ret z
            ld bc, $FD6F
            call as_state
            ret c
            ld a, (ix + L_UNDER)    ; not on steel
            and 15
            cp 9
            ret z
            call as_ahead
            ret c
            ld a, 8
            call as_used
            ld a, (ix + L_ST)
            and $6F
            ld (ix + L_ST), a
            ld a, (ix + L_ST + 1)
            and $FD
            or $08
            ld (ix + L_ST + 1), a
            ld hl, an_mine
            call lem_set
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            inc hl
            ld (ix + L_Y), l
            ld (ix + L_Y + 1), h
            ret

as_digger:
            ld a, (skills + 7)
            or a
            ret z
            ld a, (ix + L_UNDER)    ; not on steel (the first choice only)
            and 15
            cp 9
            ret z
            ld bc, $F57F
            call as_state
            ret c
            ld a, 9
            call as_used
            ld a, (ix + L_ST)
            and $7F
            or $10
            ld (ix + L_ST), a
            ld a, (ix + L_ST + 1)
            and $F5
            ld (ix + L_ST + 1), a
            ld hl, an_dig
            call lem_set
            ld (ix + L_FRAME), $11
            ld (ix + L_1F), 8
            ret

; NC if the state has none of the bits in BC; if it has, the other
; lemming under the cursor (doing nothing special) is tried, IX it; carry
; if neither will do
as_state:
            ld a, (ix + L_ST)
            and c
            jp nz, ast_other
            ld a, (ix + L_ST + 1)
            and b
            ret z
ast_other:
            ld a, (free_idx)
            cp $FF
            scf
            ret z
            ld ix, (free_ptr)
            ld a, (ix + L_ST)
            and c
            scf
            ret nz
            ld a, (ix + L_ST + 1)
            and b
            ret z
            scf
            ret

; carry if the cell ahead is one-way against the lemming, or steel
as_ahead:
            ld a, (ix + L_AHEAD)
            and 15
            ld b, 7
            ld c, a
            ld a, (ix + L_DIR)
            cp 1
            jp z, aa_dir
            ld b, 8
aa_dir:
            ld a, c
            cp b
            scf
            ret z
            cp 9
            jp z, aa_steel
            or a
            ret
aa_steel:
            call sfx                ; (3287h: steel ahead, a click)
            db 18
            scf
            ret

; ------------------------------------------------------------------ the panel (3AC8h)

; the panel each tick: the selected skill's box, the numbers that changed
; (each shown 2 ticks after it changes, the release rate and the selection
; held meanwhile), the status line's IN %, the minimap
panel_update:
            ld a, (sel_skill)
            ld hl, sel_shown
            cp (hl)
            jp z, pu_slots
            call hl_draw
            ld a, (sel_shown)
            call hl_erase
            ld a, (c84)
            cp 2
            jp nz, pu_c84
            ld a, (sel_skill)
            ld (sel_shown), a
            ld a, $FF
            ld (c84), a
pu_c84:
            ld hl, c84
            inc (hl)
pu_slots:
            ld b, 0
pu_slot:
            push bc
            call slot_value         ; A = its number
            ld c, a
            ld hl, pan_shown
            add hl, de
            or a
            jp z, pu_change
            cp (hl)
            jp z, pu_next
pu_change:
            push hl
            ld hl, pan_c
            add hl, de
            ld a, (hl)
            cp 2
            jp nz, pu_count
            ex (sp), hl
            ld (hl), c
            ex (sp), hl
            ld (hl), $FF
pu_count:
            inc (hl)
            pop hl
            ld a, b
            call pan_number
pu_next:
            pop bc
            inc b
            ld a, b
            cp 10
            jp nz, pu_slot
            call st_percent
            jp minimap

; A = slot B's number (0: the lowest release rate, 1: the release rate, 2-9
; the skills), DE = B
slot_value:
            ld e, b
            ld d, 0
            ld a, b
            or a
            jp nz, sv_1
            ld a, (rel_rate_min)
            ret
sv_1:
            dec a
            jp nz, sv_skill
            ld a, (rel_rate)
            ret
sv_skill:
            ld hl, skills - 2
            add hl, de
            ld a, (hl)
            ret

; slot A's number C on the panel, if it isn't there already: two digits at
; (16 * slot + 4, 177), colour 3 on 0; 0 is a block of colour 3 (762Ah)
pan_number:
            ld e, a
            ld d, 0
            ld hl, pan_drawn
            add hl, de
            ld a, (hl)
            cp c
            ret z
            ld (hl), c
            ld a, e                 ; HL = its x
            add a, a
            add a, a
            add a, a
            add a, a
            ld l, a
            ld h, 0
            ld a, c
            or a
            jp nz, pn_digits
            ld de, 4
            add hl, de
            ld de, 8
            ld b, PANEL_TOP + 17
            ld c, 8
            ld a, 3
            jp fill_rect
pn_digits:
            ld (pn_x), hl
            ld b, 0                 ; tens, units
pn_div:
            sub 10
            jp c, pn_got
            inc b
            jp pn_div
pn_got:
            add a, 10
            ld (pn_units), a
            ld a, b
            cp 10
            jp c, pn_t
            ld a, 9
pn_t:
            add a, a                ; the tens: item 23 + 2t's columns 4-7
            add a, 23
            ld l, a
            ld h, 0
            call ext_item
            ld hl, 32
            add hl, de
            ex de, hl
            ld hl, (pn_x)
            ld bc, 4
            add hl, bc
            call pn_cols
            ld a, (pn_units)        ; the units: item 24 + 2u's columns 0-3
            add a, a
            add a, 24
            ld l, a
            ld h, 0
            call ext_item
            ld hl, (pn_x)
            ld bc, 8
            add hl, bc
            ; on into pn_cols

; 4 columns of 8 from DE (a mask: 1 colour 3, else 0) to Layer 2's x = HL, row 177
pn_cols:
            ld b, 4
pnc_col:
            push bc
            push hl
            push de
            call l2_col
            ld de, PANEL_TOP + 17
            add hl, de
            pop de
            ld b, 8
pnc_px:
            ld a, (de)
            cp 1
            ld a, 3
            jp z, pnc_put
            xor a
pnc_put:
            ld (hl), a
            inc hl
            inc de
            djnz pnc_px
            pop hl
            inc hl
            pop bc
            djnz pnc_col
            ret

; the selected skill's box, colour 3, at slot A: 16 x 24 from row 176 (780Dh)
hl_draw:
            add a, a
            add a, a
            add a, a
            add a, a
            ld l, a
            ld h, 0
            push hl
            ld de, 16
            ld b, PANEL_TOP + 16
            ld c, 1
            ld a, 3
            call fill_rect
            pop hl
            push hl
            ld de, 16
            ld b, PANEL_TOP + 39
            ld c, 1
            ld a, 3
            call fill_rect
            pop hl
            push hl
            ld de, 1
            ld b, PANEL_TOP + 17
            ld c, 22
            ld a, 3
            call fill_rect
            pop hl
            ld de, 15
            add hl, de
            ld de, 1
            ld b, PANEL_TOP + 17
            ld c, 22
            ld a, 3
            jp fill_rect

; the box at slot A taken away: the panel as it was there (its number shown again) (789Eh)
hl_erase:
            ld e, a
            ld d, 0
            ld hl, pan_drawn
            add hl, de
            ld (hl), $FF
            ld hl, pan_shown
            add hl, de
            ld (hl), 0
            ld hl, pan_c
            add hl, de
            ld (hl), 0
            ld a, e
            add a, a
            add a, a
            add a, a
            add a, a
            ld l, a
            ld h, 0
            ld de, 16
            ld b, 16
            ld c, 24
            jp panel_restore

; the whole panel as it was drawn first, every number drawn and the first
; skill selected (39CEh), the status line's words
panel_start:
            ld hl, 0
            ld de, 320
            ld b, 0
            ld c, 40
            call panel_restore
            ld hl, pan_drawn
            ld b, 10
ps_drawn:
            ld (hl), $FF
            inc hl
            djnz ps_drawn
            ld b, 0
ps_slot:
            push bc
            call slot_value
            ld c, a
            ld a, b
            call pan_number
            pop bc
            inc b
            ld a, b
            cp 10
            jp nz, ps_slot
            ld a, (sel_skill)
            call hl_draw
            call minimap_all
            jp panel_update

; ------------------------------------------------------------------ the status line

; the status line's text, the words where they stay
status_start:
            ld hl, st_text
            ld b, 40
ss_blank:
            ld (hl), ' '
            inc hl
            djnz ss_blank
            ld hl, st_words
ss_word:
            ld e, (hl)              ; its column, then the letters, 0
            ld a, e
            cp $FF
            jp z, ss_done
            ld d, 0
            push hl
            ld hl, st_text
            add hl, de
            ex de, hl
            pop hl
            inc hl
ss_ch:
            ld a, (hl)
            inc hl
            or a
            jp z, ss_word
            ld (de), a
            inc de
            jp ss_ch
ss_done:
            ld hl, st_shown
            ld b, 40
ss_shown:
            ld (hl), $FF
            inc hl
            djnz ss_shown
            ret

st_words:   db 14, "OUT", 0
            db 23, "IN", 0
            db 28, "%", 0
            db 31, "TIME", 0
            db 37, "-", 0
            db $FF

; the numbers into the text (OUT, the time; IN % is the panel's), then the
; letters that changed on the screen
status_update:
            ld hl, st_text + 18     ; OUT
            ld a, (lems_out)
            call st_num
            ld a, (clock + 1)       ; the time: m-ss
            add a, '0'
            ld (st_text + 36), a
            ld a, (clock)
            ld b, '0' - 1
su_t:
            inc b
            sub 10
            jp nc, su_t
            add a, 10 + '0'
            ld (st_text + 39), a
            ld a, b
            ld (st_text + 38), a
            ld hl, st_text          ; the letters that changed
            ld de, st_shown
            ld c, 0
su_ch:
            ld a, (de)
            cp (hl)
            jp z, su_same
            ld a, (hl)
            ld (de), a
            push hl
            push de
            push bc
            call st_char
            pop bc
            pop de
            pop hl
su_same:
            inc hl
            inc de
            inc c
            ld a, c
            cp 40
            jp nz, su_ch
            ret

; A (0-255) at HL, left-aligned in 3 columns, as the original's (4B68h)
st_num:
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            dec hl
            dec hl
            ld b, 0
stn_h:
            sub 100
            jp c, stn_h1
            inc b
            jp stn_h
stn_h1:
            add a, 100
            ld c, a
            ld a, b
            or a
            jp z, stn_t
            add a, '0'
            ld (hl), a
            inc hl
stn_t:
            ld a, c
            ld c, 0
stn_tl:
            sub 10
            jp c, stn_t1
            inc c
            jp stn_tl
stn_t1:
            add a, 10
            ld e, a
            ld a, c
            or b
            jp z, stn_u
            ld a, c
            add a, '0'
            ld (hl), a
            inc hl
stn_u:
            ld a, e
            add a, '0'
            ld (hl), a
            ret

; IN %: saved * 100 / lemmings, right-aligned at columns 26-27 (100 at 25-27)
st_percent:
            ld a, (saved)
            call percent
sp_pct:
            ld hl, st_text + 25
            ld (hl), ' '
            cp 100
            jp nz, sp_2
            ld (hl), '1'
            inc hl
            ld (hl), '0'
            inc hl
            ld (hl), '0'
            ret
sp_2:
            inc hl
            ld b, '0' - 1
sp_t:
            inc b
            sub 10
            jp nc, sp_t
            add a, 10 + '0'
            ld c, a
            ld a, b
            cp '0'
            jp nz, sp_tens
            ld a, ' '
sp_tens:
            ld (hl), a
            inc hl
            ld (hl), c
            ret

; letter A at column C of the status line, in the game's own letters
; (EXTRA.BIN's, 8 x 16): % 0-9 - A-Z; anything else blank
st_char:
            ld b, 0
            cp '%'
            jp z, sch_item
            ld b, 1
            sub '0'
            cp 10
            jp c, sch_n
            ld b, 11
            add a, '0'
            cp '-'
            jp z, sch_item
            sub 'A'
            cp 26
            jp nc, sch_blank
            add a, 12
            ld b, a
            jp sch_item
sch_n:
            add a, b
            ld b, a
sch_item:
            push bc
            ld a, (ext_font)
            add a, b
            ld l, a
            ld h, 0
            call ext_item           ; DE = its pixels, 16 a column
            pop bc
            ld l, c                 ; x = 8 * column
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld b, 8
sch_col:
            push bc
            push hl
            push de
            call l2_col
            ld de, PANEL_TOP
            add hl, de
            pop de
            ld b, 16
sch_px:
            ld a, (de)
            cp $FF
            jp nz, sch_put
            xor a
sch_put:
            ld (hl), a
            inc hl
            inc de
            djnz sch_px
            pop hl
            inc hl
            pop bc
            djnz sch_col
            ret
sch_blank:
            ld l, c
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, 8
            ld b, PANEL_TOP
            ld c, 16
            xor a
            jp fill_rect

; ------------------------------------------------------------------ the panel's own copy

; the panel as panel_draw made it (Layer 2's rows 188-227) into PANEL_PAGE,
; 40 bytes a column
panel_save:
            ld a, PANEL_PAGE
            nextreg $52, a
            inc a
            nextreg $53, a
            ld hl, 0
            ld de, SRC
pv_col:
            push hl
            push de
            call l2_col
            ld de, PANEL_TOP
            add hl, de
            pop de
            ld bc, 40
            ldir
            pop hl
            inc hl
            ld a, h
            cp 320 >> 8
            jp nz, pv_col
            ld a, l
            cp 320 & $FF
            jp nz, pv_col
            ret

; the panel as it was at x = HL, DE wide, rows B to B + C - 1 (the panel's: 0-39)
panel_restore:
            ld a, PANEL_PAGE
            nextreg $52, a
            inc a
            nextreg $53, a
prs_col:
            push hl
            push de
            push bc
            push hl                 ; from SRC + x * 40 + B
            ld d, h
            ld e, l
            add hl, hl
            add hl, hl
            add hl, de
            add hl, hl
            add hl, hl
            add hl, hl
            ld e, b
            ld d, SRC >> 8
            add hl, de
            ex (sp), hl
            call l2_col             ; to its column's row PANEL_TOP + B
            ld a, b
            add a, PANEL_TOP
            ld l, a
            ex de, hl
            pop hl
            ld b, 0
            ldir
            pop bc
            pop de
            pop hl
            inc hl
            dec de
            ld a, d
            or e
            jp nz, prs_col
            ret

; ------------------------------------------------------------------ the minimap

; The level as 104 x 20 (a pixel for each 16 columns and 8 rows, set when
; more than 8 of the 16 are terrain: 796Fh), lemmings as dots, the view as
; a box (7A5Ah, 6FE2h), on the panel at (208, 178). Each tick works out 8
; of its columns (as the original does) into MM_PAGE.

MM_W        EQU 104
MM_X        EQU 208
MM_TOP      EQU PANEL_TOP + 18

; every column worked out
minimap_all:
            xor a
            ld (mm_slice), a
            ld b, 13
mma_loop:
            push bc
            call mm_work
            pop bc
            djnz mma_loop
            ret

; the minimap's next 8 columns worked out, then drawn
minimap:
            call mm_work
            jp mm_draw

; 8 columns (mm_slice * 8 ...) of the minimap from the terrain, into MM_PAGE
; at 32 bytes a column (rows 0-19: 7 or 0)
mm_work:
            ld a, (mm_slice)
            ld b, a
            inc a
            cp 13
            jp c, mmw_next
            xor a
mmw_next:
            ld (mm_slice), a
            ld a, b                 ; the first column: slice * 8
            add a, a
            add a, a
            add a, a
            ld (mm_j), a
            ld b, 8
mmw_col:
            push bc
            ld hl, mm_count         ; 20 counts
            ld b, 20
mmw_clr:
            ld (hl), 0
            inc hl
            djnz mmw_clr
            ld a, (mm_j)            ; the level's columns 16j ... 16j + 15
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld b, 16
mmw_lcol:
            push bc
            push hl
            call terr_col           ; HL = the column (slot 1)
            ld de, 16               ; rows 16, 24 ... 168 (past 159: none)
            add hl, de
            ld de, mm_count
            ld b, 18
mmw_row:
            ld a, (hl)
            and 8
            jp z, mmw_air
            ld a, (de)
            inc a
            ld (de), a
mmw_air:
            inc de
            ld a, l
            add a, 8
            ld l, a
            jp nc, mmw_nc
            inc h
mmw_nc:
            djnz mmw_row
            pop hl
            inc hl
            pop bc
            djnz mmw_lcol
            ld a, MM_PAGE           ; the column into MM_PAGE (slot 0)
            nextreg $50, a
            ld (win0), a
            ld a, (mm_j)
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, mm_count
            ld b, 20
mmw_put:
            ld a, (de)
            cp 9
            ld a, 7
            jp nc, mmw_set
            xor a
mmw_set:
            ld (hl), a
            inc hl
            inc de
            djnz mmw_put
            ld hl, mm_j
            inc (hl)
            pop bc
            djnz mmw_col
            ret

; the minimap on the panel: its first row black, then its rows 0-18; the
; lemmings (colour 2) and the view's box (colour 3) over them, put
; together in MM_PAGE's second half first
mm_draw:
            ld a, MM_PAGE
            nextreg $50, a
            ld (win0), a
            ld hl, 0                ; the columns, a row down
            ld de, $1000
            ld b, MM_W
mmd_col:
            push bc
            push hl
            push de
            xor a
            ld (de), a
            inc de
            ld bc, 19
            ldir
            pop hl
            ld bc, 32
            add hl, bc
            ex de, hl
            pop hl
            add hl, bc
            pop bc
            djnz mmd_col
            ld ix, lem_tab          ; the lemmings: (x / 16, (y - 32) / 8 + 1), y 32-175
            ld a, (released)
            or a
            jp z, mmd_box
            ld b, a
mmd_lem:
            ld a, (ix + L_GONE)
            inc a
            jp z, mmd_nl
            ld l, (ix + L_Y)
            ld h, (ix + L_Y + 1)
            ld de, -32
            add hl, de
            bit 7, h
            jp nz, mmd_nl
            ld de, -(176 - 32)
            add hl, de
            bit 7, h
            jp z, mmd_nl
            ld de, 176 - 32
            add hl, de
            srl l
            srl l
            srl l
            inc l
            ld e, l                 ; the row
            ld l, (ix + L_X)
            ld h, (ix + L_X + 1)
            bit 7, h
            jp nz, mmd_nl
            ld a, l                 ; x / 16
            srl h
            rra
            srl h
            rra
            srl h
            rra
            srl h
            rra
            cp MM_W
            jp nc, mmd_nl
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld d, $10
            add hl, de
            ld (hl), 2
mmd_nl:
            ld de, LREC
            add ix, de
            djnz mmd_lem
mmd_box:
            ld hl, (scroll)         ; the box: from x = scroll / 16, 24 wide, 20 high
            srl h
            rr l
            srl h
            rr l
            srl h
            rr l
            srl h
            rr l
            ld (mm_bx), hl
            ld b, 24
mmd_bcol:
            push hl
            ld a, l
            cp MM_W
            jp nc, mmd_bnext
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, $1000
            add hl, de
            ld (hl), 3              ; top
            ld de, 19
            add hl, de
            ld (hl), 3              ; bottom
            ld a, b
            cp 24
            jp z, mmd_side
            cp 1
            jp nz, mmd_bnext
mmd_side:
            push bc
            ld de, -18
            add hl, de
            ld b, 18
mmd_sd:
            ld (hl), 3
            inc hl
            djnz mmd_sd
            pop bc
mmd_bnext:
            pop hl
            inc hl
            djnz mmd_bcol
            ld hl, $1000            ; then to Layer 2
            ld de, MM_X
            ld b, MM_W
mmd_copy:
            push bc
            push hl
            push de
            ex de, hl
            call l2_col
            ld de, MM_TOP
            add hl, de
            ex de, hl
            pop bc                  ; (the x)
            pop hl
            push hl
            push bc
            ld bc, 20
            ldir
            pop de
            inc de
            pop hl
            ld bc, 32
            add hl, bc
            pop bc
            djnz mmd_copy
            ret
