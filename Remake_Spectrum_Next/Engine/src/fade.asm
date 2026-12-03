; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; fade.asm: the fades between the screens, as the PC's (53CAh, 53F6h): once a
; VGA frame each colour's red, green and blue (VGA 0-63) move 2 nearer where
; they're going, from black up to the screen's colours or down to black; 32
; frames, about half a second.
;
; A fade works on a list of the palettes' entries it changes: the palette
; (NextReg 43h's value), the first entry, how many, and their colours, VGA
; 6-bit (3 bytes each); then 0.

; black at once (before the screen is drawn): the list at HL
fade_black:
            ld (fd_list), hl
            xor a
            ld (fd_out), a
            ld c, 0
            jp fade_write

; from black up to the colours (32 frames)
fade_in:
            ld (fd_list), hl
            xor a
            ld (fd_out), a
            ld c, a
fi_step:
            push bc
            call fade_write
            call wait_frame
            pop bc
            inc c
            inc c
            ld a, c
            cp 66
            jp c, fi_step
            ret

; from the colours down to black (32 frames)
fade_out:
            ld (fd_list), hl
            ld a, 1
            ld (fd_out), a
            ld c, 2
fo_step:
            push bc
            call wait_frame
            call fade_write
            pop bc
            inc c
            inc c
            ld a, c
            cp 66
            jp c, fo_step
            ret

; the list's colours with C taken off (fading out) or at most C (in)
fade_write:
            ld hl, (fd_list)
fw_entry:
            ld a, (hl)
            or a
            ret z
            nextreg $43, a
            inc hl
            ld a, (hl)
            nextreg $40, a
            inc hl
            ld b, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            push hl
            ex de, hl
fw_colour:
            call fw_comp            ; red
            rrca
            rrca
            rrca
            ld e, a
            call fw_comp            ; green
            add a, a
            add a, a
            or e
            ld e, a
            call fw_comp            ; blue
            ld d, a
            srl a
            or e
            nextreg $44, a
            ld a, d
            and 1
            nextreg $44, a
            djnz fw_colour
            pop hl
            jp fw_entry

; A = the component at HL (HL on) faded by C, as the Next's 3 bits
fw_comp:
            ld a, (fd_out)
            or a
            ld a, (hl)
            inc hl
            jp nz, fwc_out
            cp c
            jp c, fwc_3
            ld a, c
            jp fwc_3
fwc_out:
            sub c
            jp nc, fwc_3
            xor a
fwc_3:
            push hl
            ld hl, pal_6to3
            add a, l
            ld l, a
            ld a, 0
            adc a, h
            ld h, a
            ld a, (hl)
            pop hl
            ret

; ------------------------------------------------------------------ the level's

; a level's colours: Layer 2's and the sprites' 16 (the cursor's too), the status line's
fade_level:
            db $10, 0, 16
            dw level_pal6
            db $10, UI_BG, 4
            dw ui_pal6
            db $20, 0, 16
            dw level_pal6
            db 0

ui_pal6:    db 0, 0, 36             ; (ui_cols, in VGA's 0-63)
            db 45, 45, 45
            db 63, 63, 0
            db 27, 27, 27
