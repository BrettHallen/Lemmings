; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; sound.asm: the music and the sound effects, through the game's own Tandy
; 1000 driver (tandysnd.dat, MUSIC/DRIVER.BIN) as the viewer ports it
; (../../Viewer/src/tandy.asm, on the AY chips).
;
; The game asks the driver for a tune or an effect with INT 61h, and its
; timer interrupt ticks the driver once a VGA frame. Here the game only
; leaves its asks in snd_stop_q, snd_tune_q and snd_eff (the last effect
; asked for wins, as the driver keeps only the last too), and the timer
; interrupt passes them on and ticks the driver, once a VGA frame, with the
; driver's block (pages 16-18) in slots 0-2 meanwhile.

; ------------------------------------------------------------------ the game's asks

; the effect in the byte after the call (all registers and flags kept)
sfx:
            ex (sp), hl
            push af
            ld a, (snd_opt)         ; (none with the sound off)
            or a
            jp z, sfx_off
            ld a, (hl)
            ld (snd_eff), a
sfx_off:
            pop af
            inc hl
            ex (sp), hl
            ret

; effect A
sfx_a:
            push af
            ld a, (snd_opt)
            or a
            jp z, sfa_off
            pop af
            ld (snd_eff), a
            ret
sfa_off:
            pop af
            ret

; tune A (1-21), then one tick at once, as the game (03B4h); none unless
; the menu's sound option has the music on (snd_opt bit 1, as [25A7h])
snd_tune:
            push af
            ld a, (snd_opt)
            and 2
            jp z, sfa_off
            pop af
            ld (snd_tune_q), a
            ret

; everything stopped (AH=2), and nothing asked for still to come
snd_stop:
            xor a
            ld (snd_eff), a
            ld (snd_tune_q), a
            inc a
            ld (snd_stop_q), a
            ret

; the level's tune at the start sequence's tick 55 (03ADh): the next of 17
; in turn after a level passed, or the special level's own (482Fh)
snd_level_tune:
            ld a, (special)
            or a
            jp z, slt_normal
            ld e, a
            ld d, 0
            ld hl, tunes_special - 1
            add hl, de
            ld a, (hl)
            jp snd_tune
slt_normal:
            ld hl, tune_n
            ld a, (tune_next)
            or a
            jp z, slt_n
            xor a
            ld (tune_next), a
            ld a, (hl)
            inc a
            cp 17
            jp c, slt_set
            xor a
slt_set:
            ld (hl), a
slt_n:
            ld e, (hl)
            ld d, 0
            ld hl, tunes
            add hl, de
            ld a, (hl)
            jp snd_tune

; the tunes in turn (4877h): Lemming 1-3, Mountain King, Ten Lemmings, Can-can,
; Tim 1-4, Doggie, Tim 5-10; and the 4 special levels' (4888h)
tunes:      db 6, 7, 8, 10, 11, 4, 12, 13, 14, 15, 5, 16, 17, 18, 19, 20, 21
tunes_special: db 1, 9, 3, 2

; ------------------------------------------------------------------ in the timer interrupt

; once a VGA frame: the asks passed on, then the driver's tick (and the AY)
snd_irq:
            ld a, (drv_ok)
            or a
            ret z
            ld bc, REG_SELECT       ; slots 0-2 kept (the game's code never reads a
            ld a, $50               ; NextReg through the ports with interrupts on)
            out (c), a
            inc b
            in e, (c)
            dec b
            inc a
            out (c), a
            inc b
            in d, (c)
            dec b
            inc a
            out (c), a
            inc b
            in a, (c)
            push af
            push de
            push ix
            nextreg $50, DRV_PAGE
            nextreg $51, DRV_PAGE + 1
            nextreg $52, DRV_PAGE + 2
            ld a, (snd_stop_q)
            or a
            jp z, sq_tune
            xor a
            ld (snd_stop_q), a
            call drv_stop
sq_tune:
            ld a, (snd_tune_q)
            or a
            jp z, sq_eff
            ld b, a
            xor a
            ld (snd_tune_q), a
            ld a, b
            call drv_tune
            call drv_tick
sq_eff:
            ld a, (snd_eff)
            or a
            jp z, sq_tick
            ld b, a
            xor a
            ld (snd_eff), a
            ld a, b
            call drv_effect
sq_tick:
            call drv_tick
            pop ix
            pop de
            pop af
            nextreg $52, a
            ld a, e
            nextreg $50, a
            ld a, d
            nextreg $51, a
            ret

; ------------------------------------------------------------------ at the start

; the AYs as the Tandy's one chip (mono, silent), the driver's rates for the
; video timing A (0-7), and MUSIC/DRIVER.BIN into pages 16-18 (none: silence)
snd_init:
            ld e, a
            ld d, 0
            ld hl, ay_noise
            add hl, de
            ld a, (hl)
            ld (ay_noise_np), a
            ld hl, ay_scales
            add hl, de
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld (ay_scale), hl
            ld a, $08               ; Turbosound on (the AYs' selection works)
            call get_reg
            or $02
            nextreg $08, a
            ld a, $09               ; AYs 0 and 1 in mono, as the Tandy's one speaker
            call get_reg
            or $60
            nextreg $09, a
            call ay_silence
            ld ix, drv_name
            ld a, DRV_PAGE
            ld b, 3
            call load_file
            ret c
            ld a, 1
            ld (drv_ok), a
            jp snd_stop             ; (as the game: AH=2 before anything plays)
