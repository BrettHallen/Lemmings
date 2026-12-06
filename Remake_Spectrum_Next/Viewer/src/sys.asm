; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; sys.asm: the timer, the keys and the files (after the Defender of the Crown
; ports' sys.asm).
;
; The timer: CTC channel 0 interrupts every 256 * 64 clocks (about 1709 a
; second at 28 MHz). Each period adds its length, in 65536ths of a frame, to
; two counts: one at a VGA display's 70.086 frames a second (vframes, which
; the viewer's animations count), and one at the music driver's rate, a tick
; each time it wraps. The game ticks the driver once a frame of its display,
; so at 70.086 a second with the VGA graphics, or 59.923 on a Tandy 1000's own
; display (T switches). CTC channel 1 counts channel 0's periods, so those of
; an interrupt lost (the DMA holding the CPU, interrupts off while a file is
; read) still count, up to 255 of them.

; ------------------------------------------------------------------ the interrupt

ctc_isr:
            push af
            push bc
            push de
            push hl
            push ix
            push iy
            nextreg $C9, $01        ; acknowledge CTC 0, or it blocks the next one
            ld bc, CTC1             ; the periods since the last interrupt, by channel 1's count
            in a, (c)
            ld hl, ctc1_last
            ld b, (hl)
            ld (hl), a
            ld a, b
            sub (hl)
            jp z, ci_done
            ld (ci_n), a
ci_period:
            ld de, (step_vga)       ; the VGA's frames
            ld hl, (acc_vga)
            add hl, de
            ld (acc_vga), hl
            jp nc, ci_music
            ld hl, (vframes)
            inc hl
            ld (vframes), hl
ci_music:
            ld de, (step_drv)       ; the driver's ticks
            ld hl, (acc_drv)
            add hl, de
            ld (acc_drv), hl
            jp nc, ci_next
            call drv_tick
            ld hl, (dticks)
            inc hl
            ld (dticks), hl
ci_next:
            ld hl, ci_n
            dec (hl)
            jp nz, ci_period
ci_done:
            pop iy
            pop ix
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

; the driver's ticks at a VGA display's rate (A = 0) or a Tandy 1000's (A = 1)
set_drv_rate:
            ld (drv_tandy), a
            ld hl, 0                ; (no driver read: never tick it)
            ld b, a
            ld a, (drv_ok)
            or a
            jp z, sdr_set
            ld a, b
            or a
            ld hl, (step_vga)
            jp z, sdr_set
            ld hl, (step_tandy)
sdr_set:
            ld (step_drv), hl
            ret

; ------------------------------------------------------------------ the waits

; the program waits here, with nothing to do until the next interrupt (the
; test's model moves its clock on to it at once)
idle:
            ret

; until the next of the VGA's frames (70.086 a second)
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
; keys_held (the low byte, then the high). The Next's cursor keys are Caps + 5-8.
key_table:
            db $EF, $08, 1, K_UP & $FF, K_UP >> 8                ; Caps + 7
            db $EF, $10, 1, K_DOWN & $FF, K_DOWN >> 8            ; Caps + 6
            db $F7, $10, 1, K_LEFT & $FF, K_LEFT >> 8            ; Caps + 5
            db $EF, $04, 1, K_RIGHT & $FF, K_RIGHT >> 8          ; Caps + 8
            db $BF, $01, 2, K_ENTER & $FF, K_ENTER >> 8
            db $7F, $01, 2, K_SPACE & $FF, K_SPACE >> 8
            db $FB, $10, 0, K_T & $FF, K_T >> 8
            db $DF, $02, 0, K_O & $FF, K_O >> 8
            db $DF, $01, 0, K_P & $FF, K_P >> 8
            db $F7, $01, 0, K_1 & $FF, K_1 >> 8                  ; 1-5
            db $F7, $02, 0, (K_1 << 1) & $FF, (K_1 << 1) >> 8
            db $F7, $04, 0, (K_1 << 2) & $FF, (K_1 << 2) >> 8
            db $F7, $08, 0, (K_1 << 3) & $FF, (K_1 << 3) >> 8
            db $F7, $10, 0, (K_1 << 4) & $FF, (K_1 << 4) >> 8
            db $EF, $10, 0, (K_1 << 5) & $FF, (K_1 << 5) >> 8    ; 6
KEYS        EQU 15

; HL = the keys held now: the keyboard and the joysticks (Mega Drive /
; Kempston in either port: the stick as the cursor keys, any fire as Enter)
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
            ld ix, key_table
            ld hl, 0
            ld b, KEYS
sk_key:
            push bc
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
            ld a, h
            or (ix + 4)
            ld h, a
sk_next:
            ld de, 5
            add ix, de
            pop bc
            djnz sk_key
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
            or K_ENTER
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

; keys_held, and keys_hit: the keys gone down since the last call; the cursor
; keys held repeat (after REPEAT_DELAY frames, then every REPEAT_RATE)
REPEAT_DELAY EQU 20
REPEAT_RATE EQU 3
read_keys:
            call scan_keys
            ld de, (keys_held)
            ld (keys_held), hl
            ld a, e                 ; the new: held now, not before
            cpl
            and l
            ld c, a
            ld a, d
            cpl
            and h
            ld b, a
            ld a, l                 ; the cursor keys held: repeat
            and K_REPEATS
            jp z, rk_norep
            ld a, c
            and K_REPEATS
            jp z, rk_held
            ld a, REPEAT_DELAY      ; (just gone down: the delay first)
            ld (rep_count), a
            jp rk_done
rk_held:
            ld a, (rep_count)
            dec a
            ld (rep_count), a
            jp nz, rk_done
            ld a, REPEAT_RATE
            ld (rep_count), a
            ld a, l
            and K_REPEATS
            or c
            ld c, a
            jp rk_done
rk_norep:
            xor a
            ld (rep_count), a
rk_done:
            ld (keys_hit), bc
            ret

; ------------------------------------------------------------------ files

; esxDOS (RST 08h) needs the 48K BASIC ROM in slots 0-1 and the standard
; memory in slots 2-4 (banks 5 and 2); the driver's pages go back after
files_on:
            nextreg $50, $FF
            nextreg $51, $FF
            nextreg $52, 10
            nextreg $53, 11
            nextreg $54, 4
            ret

files_off:
            call drv_on
            ld bc, CTC1             ; (the periods while interrupts were off: not made up)
            in a, (c)
            ld (ctc1_last), a
            ret

drv_on:
            nextreg $52, DRV_PAGE
            nextreg $53, DRV_PAGE + 1
            nextreg $54, DRV_PAGE + 2
            ret

; between two file calls: the driver's pages back and interrupts on for a
; moment, so a CTC interrupt that came meanwhile is taken (and the periods
; since the last, counted by CTC 1, are made up: the music goes on while a
; file loads), then esxDOS's memory back
lf_breathe:
            call drv_on
            ei
            call idle               ; (a waiting interrupt is taken here, after the instruction after EI)
            di
            jp files_on

; the file named at IX (from the NEX's folder) into B pages from page A, 8K
; each through slot 7 (the last may be short); carry if it can't be read (and
; a red border). It's read 1K at a time with the music ticked in between
; (lf_breathe): reading the SD card takes long enough that a tune would
; otherwise hang on a note while a style or a special picture loads.
load_file:
            ld (lf_page), a
            di
            call files_on
            push bc
            ld a, '*'
            ld b, $01               ; read; the file must exist
            rst $08
            db F_OPEN
            pop bc
            jp c, lf_failed
            ld (file_handle), a
lf_next:
            push bc
            ld a, (lf_page)
            nextreg $57, a
            ld hl, WINDOW
            ld (lf_addr), hl
            ld b, 8
lf_chunk:
            push bc
            call lf_breathe
            ld a, (file_handle)
            ld ix, (lf_addr)
            ld bc, $0400
            rst $08
            db F_READ
            pop de
            jp c, lf_close_pop
            ld hl, (lf_addr)
            inc h
            inc h
            inc h
            inc h
            ld (lf_addr), hl
            ld b, d
            djnz lf_chunk
            pop de
            ld hl, lf_page
            inc (hl)
            ld b, d
            djnz lf_next
            ld a, (file_handle)
            rst $08
            db F_CLOSE
            call files_off
            ei
            or a
            ret
lf_close_pop:
            pop de
lf_close:
            ld a, (file_handle)
            rst $08
            db F_CLOSE
lf_failed:
            call files_off
            ld a, 2                 ; a red border
            out ($FE), a
            ei
            scf
            ret

; the file named at IX into memory at HL (from 4000h on), BC bytes
load_to:
            ld (lt_addr), hl
            ld (lt_len), bc
            di
            call files_on
            ld a, '*'
            ld b, $01
            rst $08
            db F_OPEN
            jp c, lf_failed
            ld (file_handle), a
            ld ix, (lt_addr)
            ld bc, (lt_len)
            rst $08
            db F_READ
            jp c, lf_close
            ld a, (file_handle)
            rst $08
            db F_CLOSE
            call files_off
            ei
            or a
            ret
