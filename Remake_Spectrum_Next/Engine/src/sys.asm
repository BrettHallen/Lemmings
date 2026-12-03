; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; sys.asm: the timer, the keys, the mouse and the files (the viewer's, after
; the Defender of the Crown ports').
;
; The timer: CTC channel 0 interrupts every 256 * 64 clocks (about 1709 a
; second at 28 MHz). Each period adds its length, in 65536ths of a VGA frame,
; to a count that ticks over 70.086 times a second (vframes): the PC game's
; frames, 5 of which are its tick. CTC channel 1 counts channel 0's periods,
; so those of an interrupt lost still count.

; ------------------------------------------------------------------ the interrupt

ctc_isr:
            push af
            push bc
            push de
            push hl
            nextreg $C9, $01        ; acknowledge CTC 0, or it blocks the next one
            ld bc, CTC1             ; the periods since the last interrupt, by channel 1's count
            in a, (c)
            ld hl, ctc1_last
            ld b, (hl)
            ld (hl), a
            ld a, b
            sub (hl)
            jp z, ci_done
            ld b, a
ci_period:
            ld de, (step_vga)
            ld hl, (acc_vga)
            add hl, de
            ld (acc_vga), hl
            jp nc, ci_next
            ld hl, (vframes)
            inc hl
            ld (vframes), hl
            push bc
            call snd_irq            ; the music driver's tick, once a VGA frame
            pop bc
ci_next:
            djnz ci_period
ci_done:
            pop hl
            pop de
            pop bc
            pop af
            ei
            reti

other_isr:
            nextreg $C8, $FF
            nextreg $C9, $FF
            nextreg $CA, $FF
            ei
            reti

; ------------------------------------------------------------------ the waits

; nothing to do until the next interrupt (the test's model moves its clock on to it)
idle:
            ret

; until the next VGA frame (70.086 a second)
wait_frame:
            ld hl, (vframes)
wfr_loop:
            push hl
            call idle
            pop hl
            ld de, (vframes)
            ld a, e
            cp l
            jp z, wfr_loop
            ret

; ------------------------------------------------------------------ the keys

; Each key: its half-row (the port's high byte), its bit, whether Caps Shift
; must be held (1), must not be (0) or doesn't matter (2), and its bit in
; keys_held. The Next's cursor keys are Caps + 5-8.
key_table:
            db $EF, $08, 1, K_UP            ; Caps + 7
            db $EF, $10, 1, K_DOWN          ; Caps + 6
            db $F7, $10, 1, K_LEFT          ; Caps + 5
            db $EF, $04, 1, K_RIGHT         ; Caps + 8
            db $FB, $01, 2, K_UP            ; Q
            db $FD, $01, 2, K_DOWN          ; A
            db $DF, $02, 2, K_LEFT          ; O
            db $DF, $01, 2, K_RIGHT         ; P
            db $7F, $01, 2, K_FIRE          ; Space
            db $7F, $04, 2, K_FIRE          ; M
            db $BF, $01, 2, K_FIRE          ; Enter
            db $7F, $02, 2, K_FAST          ; Symbol Shift
            db $7F, $08, 2, K_NEXT          ; N
            db $7F, $10, 2, K_BACK          ; B
KEYS        EQU 14

; the keys2_held bits: 1-8 (the skills), then 9, 0, Z, X, H, K
key_table2:
            db $F7, $01, 0, $01             ; 1
            db $F7, $02, 0, $02             ; 2
            db $F7, $04, 0, $04             ; 3
            db $F7, $08, 0, $08             ; 4
            db $F7, $10, 0, $10             ; 5
            db $EF, $10, 0, $20             ; 6
            db $EF, $08, 0, $40             ; 7
            db $EF, $04, 0, $80             ; 8
KEYS2A      EQU 8
key_table3:
            db $EF, $02, 0, $01             ; 9: release rate down
            db $EF, $01, 0, $02             ; 0: release rate up
            db $FE, $02, 2, $04             ; Z: the skill before
            db $FE, $04, 2, $08             ; X: the skill after
            db $BF, $10, 2, $10             ; H: pause
            db $BF, $04, 2, $20             ; K: nuke
KEYS2B      EQU 6

; L = the keys held now: the keyboard and the joysticks (Mega Drive /
; Kempston in either port: the stick as the cursor keys, any fire as fire)
scan_keys:
            ld hl, sk_rows
            ld bc, $FEFE
sk_row:
            in a, (c)
            cpl
            ld (hl), a
            inc hl
            rlc b
            jp c, sk_row
            ld a, (sk_rows)
            and 1
            ld (sk_caps), a
            ld ix, key_table2       ; the second set first
            ld b, KEYS2A
            call sk_table
            ld a, l
            ld (sk_2), a
            ld ix, key_table3
            ld b, KEYS2B
            call sk_table
            ld a, l
            ld (sk_2 + 1), a
            ld ix, key_table
            ld b, KEYS
            call sk_table
            jp sk_joy

; L = the bits of the B keys in the table at IX that are down
sk_table:
            ld l, 0
sk_key:
            ld a, (ix + 0)          ; its row: where the 0 is in the port's high byte
            ld de, sk_rows
sk_find:
            rrca
            jp nc, sk_found
            inc de
            jp sk_find
sk_found:
            ld a, (de)
            and (ix + 1)
            jp z, sk_next
            ld a, (ix + 2)
            cp 2
            jp z, sk_held
            ld c, a
            ld a, (sk_caps)
            cp c
            jp nz, sk_next
sk_held:
            ld a, l
            or (ix + 3)
            ld l, a
sk_next:
            ld de, 4
            add ix, de
            djnz sk_key
            ret
sk_joy:
            call joy_read           ; bit 0 right, 1 left, 2 down, 3 up, 4-6 fire
            ld b, a
            ld a, l
            bit 0, b
            jp z, sj_1
            or K_RIGHT
sj_1:
            bit 1, b
            jp z, sj_2
            or K_LEFT
sj_2:
            bit 2, b
            jp z, sj_3
            or K_DOWN
sj_3:
            bit 3, b
            jp z, sj_4
            or K_UP
sj_4:
            ld c, a
            ld a, b
            and $70
            ld a, c
            jp z, sj_5
            or K_FIRE
sj_5:
            ld l, a
            ret

; A = the joysticks (ports 1Fh and 37h), a port reading FFh (nothing there) left out
joy_read:
            in a, ($1F)
            cp $FF
            jp nz, jr_one
            xor a
jr_one:
            ld c, a
            in a, ($37)
            cp $FF
            jp nz, jr_two
            xor a
jr_two:
            or c
            and $7F
            ret

; keys_held, and keys_hit: the keys gone down since the last call
read_keys:
            call scan_keys
            ld a, (keys_held)
            cpl
            and l
            ld (keys_hit), a
            ld a, l
            ld (keys_held), a
            ld hl, (keys2_held)     ; the second set
            ld a, h
            cpl
            ld h, a
            ld a, l
            cpl
            ld l, a
            ld de, (sk_2)
            ld a, h
            and d
            ld h, a
            ld a, l
            and e
            ld l, a
            ld (keys2_hit), hl
            ld (keys2_held), de
            ret

; ------------------------------------------------------------------ the mouse

; A Kempston mouse moves the cursor too, once it has moved: until then its
; ports are left alone (with none, they read the same every time).
; Out: mouse_dx, mouse_dy (signed, this frame), mouse_btn (bit 0 left, 1 right)
read_mouse:
            ld bc, MOUSE_X
            in a, (c)
            ld hl, mouse_lx
            ld d, (hl)
            ld (hl), a
            sub d
            ld (mouse_dx), a
            ld e, a
            ld bc, MOUSE_Y
            in a, (c)
            ld hl, mouse_ly
            ld d, (hl)
            ld (hl), a
            sub d
            neg                     ; (the mouse's y goes up the screen)
            ld (mouse_dy), a
            or e
            ld hl, mouse_seen
            jp z, rm_still
            ld a, (hl)              ; (the first read only sets where it starts)
            or a
            jp nz, rm_moved
            ld (hl), 1
            xor a
            ld (mouse_dx), a
            ld (mouse_dy), a
            jp rm_btn
rm_moved:
            ld a, 2
            ld (mouse_on), a
            jp rm_btn
rm_still:
            ld a, (hl)
            or a
            jp nz, rm_btn
            ld (hl), 1
rm_btn:
            xor a
            ld (mouse_btn), a
            ld a, (mouse_on)
            or a
            ret z
            ld bc, MOUSE_B          ; bit 1 left, bit 0 right, 0 = pressed
            in a, (c)
            cpl
            ld b, 0
            bit 1, a
            jp z, rm_r
            set 0, b
rm_r:
            bit 0, a
            jp z, rm_set
            set 1, b
rm_set:
            ld a, b
            ld (mouse_btn), a
            ret

; ------------------------------------------------------------------ files

; esxDOS (RST 08h) needs the 48K BASIC ROM in slots 0-1 and the standard
; memory in slots 2-4 (banks 5 and 2: page 4 is the program's own); the
; pages in slots 0-3 are put back after (the menus' code is in slots 2-3).
; Interrupts are off.
files_on:
            ld hl, fo_slots
            ld a, $50
fon_keep:
            push af
            call get_reg
            ld (hl), a
            inc hl
            pop af
            inc a
            cp $54
            jp nz, fon_keep
            nextreg $50, $FF
            nextreg $51, $FF
            nextreg $52, 10
            nextreg $53, 11
            ret

files_off:
            ld a, (fo_slots)
            nextreg $50, a
            ld a, (fo_slots + 1)
            nextreg $51, a
            ld a, (fo_slots + 2)
            nextreg $52, a
            ld a, (fo_slots + 3)
            nextreg $53, a
            ld a, $FF               ; (the game's windows are mapped afresh when they're used)
            ld (win0), a
            ld (win1), a
            ld bc, CTC1             ; (the periods while interrupts were off: not made up)
            in a, (c)
            ld (ctc1_last), a
            ret

; open the file named at IX (from the NEX's folder): carry if it can't be.
; Interrupts stay off until file_close.
file_open:
            di
            call files_on
            ld a, '*'
            ld b, $01               ; read; the file must exist
            rst $08
            db F_OPEN
            jp c, fo_fail
            ld (file_handle), a
            ret
fo_fail:
            call files_off
            ld a, 2                 ; a red border
            out ($FE), a
            ei
            scf
            ret

; the next 8K of the file into page A (through slot 7): BC = the bytes read
file_page:
            nextreg $57, a
            ld a, (file_handle)
            ld ix, WINDOW
            ld bc, $2000
            rst $08
            db F_READ
            ret nc
            ld bc, 0
            ret

file_close:
            ld a, (file_handle)
            rst $08
            db F_CLOSE
            call files_off
            ei
            ret

; the file named at IX into B pages from page A: carry if it can't be read
load_file:
            ld (lf_page), a
            push bc
            call file_open
            pop bc
            ret c
lf_next:
            push bc
            ld a, (lf_page)
            call file_page
            pop de
            ld a, b
            or c
            jp z, lf_done
            ld hl, lf_page
            inc (hl)
            ld b, d
            djnz lf_next
lf_done:
            call file_close
            or a
            ret
