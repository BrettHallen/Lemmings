; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; tandy.asm: the game's Tandy 1000 music driver (tandysnd.dat, by Sound Images),
; ported to the Z80 routine by routine from its 8086 code, with the SN76496's
; registers then played on the Next's AY chips.
;
; The driver's own block (tandysnd.dat decompressed: its variables, tables,
; voices and the tunes) is in pages 16-18 at DRV (4000h), so its offset n is
; at DRV + n, and it is kept exactly as the original keeps it: every pointer
; the driver stores (the voices' order-list, pattern and arpeggio pointers,
; the instrument table) is the 8086 offset, as there. test/run_nex.py runs
; both side by side and compares the whole block after every tick. Each
; routine is named after the original's (Original_IBM/docs/disasm/
; tandy_driver.lst) and gives its address.
;
; The 8086's registers here: DI (the voice) is IX; BX (the pattern pointer)
; is HL, as a Z80 address (x2z / z2x turn an 8086 offset into one and back:
; DRV is 4000h, so only H changes).
;
;   drv_tick         AH=0: the tick (once a video frame), then the AY
;   drv_stop         AH=2: stop everything
;   drv_tune         AH=3: request tune A (1-21)
;   drv_effect       AH=4: start effect A (1-18)

D_TREQ      EQU DRV + $004A     ; the tune requested
D_TPLAY     EQU DRV + $004B     ; the tune playing
D_EREQ      EQU DRV + $004C     ; the effect requested
D_EOWN      EQU DRV + $004D     ; the effect playing (it owns tone 2)
D_762       EQU DRV + $0762
D_764       EQU DRV + $0764     ; 0764h-0768h: the noise's envelope
D_765       EQU DRV + $0765
D_766       EQU DRV + $0766
D_767       EQU DRV + $0767
D_768       EQU DRV + $0768
D_NVOL      EQU DRV + $0769     ; the noise's volume
D_NBITS     EQU DRV + $076A     ; which voices have the noise on
D_SPEED     EQU DRV + $079F     ; ticks a row
D_ROWS      EQU DRV + $07A0     ; the row's countdown
D_LATCH     EQU DRV + $07A1
D_ARPTAB    EQU DRV + $07A2     ; the arpeggio tables' offsets
D_PERTAB    EQU DRV + $0809     ; the periods, from C two octaves below middle C
D_V0        EQU DRV + $089A     ; the voices, 30h bytes each: 0-2 the music's, 3 the effects'
D_V1        EQU DRV + $08CA
D_V2        EQU DRV + $08FA
D_V3        EQU DRV + $092A
D_INSTAB    EQU DRV + $095A     ; the tune's instrument table (an 8086 offset)
D_TUNES     EQU DRV + $095C     ; the tunes' headers (the song data is relative to 095Ch)
D_EFFINS    EQU $52DA           ; the effects' instruments (an 8086 offset)
D_EFFTAB    EQU DRV + $53EA     ; the effects (effect n at + 2n)
D_HDR       EQU DRV + $5630     ; a tune header's first word (kept, never read)
D_GTRANS    EQU DRV + $5958     ; the global transpose (past the file's end, as in the original)
REL         EQU $095C

; ------------------------------------------------------------------ the 8086's offsets

; HL: an 8086 offset in the driver's block -> its Z80 address (A changes)
x2z:
            ld a, h
            add a, DRV >> 8
            ld h, a
            ret

; HL: a Z80 address in the driver's block -> its 8086 offset (A changes)
z2x:
            ld a, h
            sub DRV >> 8
            ld h, a
            ret

; the voice's pattern pointer (+2) = HL (BX), as its 8086 offset
store_bx:
            ld a, h
            sub DRV >> 8
            ld (ix + 3), a
            ld (ix + 2), l
            ret

; ------------------------------------------------------------------ the calls

drv_stop:                           ; AH=2
            jp stop_all

drv_tune:                           ; AH=3
            ld (D_TREQ), a
            ret

drv_effect:                         ; AH=4
            ld (D_EREQ), a
            ret

; ------------------------------------------------------------------ 0074h: the tick

drv_tick:
            call start_tune
            ld hl, D_ROWS
            dec (hl)
            ld ix, D_V0
            call voice_update
            ld ix, D_V1
            call voice_update
            ld ix, D_V2
            call voice_update
            ld ix, D_V3
            call voice_update
            ld a, (D_V0 + $2E)      ; the voices' noise bits (an effect's in place of voice 2's... 0x009D)
            ld hl, D_V1 + $2E
            or (hl)
            ld hl, D_V2 + $2E
            or (hl)
            ld b, a
            ld a, (D_EOWN)
            or a
            ld a, b
            jp z, tk_bits
            and $FB
            ld hl, D_V3 + $2E
            or (hl)
tk_bits:
            ld (D_NBITS), a
            call noise_owner
            ld a, (D_ROWS)          ; the row's end: the countdown again, and a requested effect
            or a
            jp nz, tk_chip
            ld a, (D_SPEED)
            ld (D_ROWS), a
            call start_effect
tk_chip:
            call write_chip
            jp ay_update

; ------------------------------------------------------------------ 00D8h: every register, every tick

; As the original writes them to port C0h, byte for byte (sn_out keeps the
; chip's registers as the bytes set them)
write_chip:
            ld hl, (D_V0 + 6)
            ld c, $80
            call wc_tone
            ld a, (D_V0 + 8)
            ld c, $90
            call wc_vol
            ld hl, (D_V1 + 6)
            ld c, $A0
            call wc_tone
            ld a, (D_V1 + 8)
            ld c, $B0
            call wc_vol
            ld a, $E5               ; the noise: white, at the clock / 1024
            call sn_out
            ld a, (D_NVOL)
            ld c, $F0
            call wc_vol
            ld a, (D_EOWN)          ; tone 2: voice 2's, or the effect's while one plays
            or a
            jp nz, wc_effect
            ld hl, (D_V2 + 6)
            ld c, $C0
            call wc_tone
            ld a, (D_V2 + 8)
            ld c, $D0
            jp wc_vol
wc_effect:
            ld hl, (D_V3 + 6)
            ld c, $C0
            call wc_tone
            ld a, (D_V3 + 8)
            ld c, $D0
            jp wc_vol

; the period HL to the tone register latched by C: (L & 0Fh) | C, then (HL & 3F0h) >> 4
wc_tone:
            ld a, l
            and $0F
            or c
            call sn_out
            ld a, l
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld b, a
            ld a, h
            and $03
            rlca
            rlca
            rlca
            rlca
            or b
            jp sn_out

; the volume A: (A xor 0Fh) | C (a volume past 15 reaches the chip as the 8086 sends it)
wc_vol:
            xor $0F
            or c
            ; (on into sn_out)

; ------------------------------------------------------------------ the SN76496, as the bytes set it

; A = a byte to port C0h: sn_regs as the chip's registers then (8 words: tone 0,
; att 0, tone 1, att 1, tone 2, att 2, noise control, noise att)
sn_out:
            push hl
            push de
            push bc
            ld c, a
            bit 7, a
            jp z, so_data
            rrca                    ; a latch: its register (bits 6-4) * 2
            rrca
            rrca
            and $0E
            ld (sn_latch), a
            call so_reg
            jp nz, so_4bits
            ld a, (hl)              ; a tone: its low 4 bits
            and $F0
            ld b, a
            ld a, c
            and $0F
            or b
            ld (hl), a
            jp so_done
so_data:
            call so_reg             ; data: to the register latched
            jp nz, so_4bits
            ld a, c                 ; a tone: bits 4-9
            and $3F
            rlca
            rlca
            rlca
            rlca
            ld b, a
            and $F0
            ld e, a
            ld a, (hl)
            and $0F
            or e
            ld (hl), a
            inc hl
            ld a, b
            and $03
            ld (hl), a
            jp so_done
so_4bits:                           ; an attenuation or the noise control: 4 bits
            ld a, c
            and $0F
            ld (hl), a
            inc hl
            ld (hl), 0
so_done:
            pop bc
            pop de
            pop hl
            ret
; HL = the latched register's word; NZ unless it is a tone (0, 2, 4)
so_reg:
            ld a, (sn_latch)
            ld e, a
            ld d, 0
            ld hl, sn_regs          ; (the latch is the register * 2: its word)
            add hl, de
            ld a, e
            and $02
            ret nz
            ld a, e
            cp 12
            jp z, so_nz
            xor a
            ret
so_nz:
            or a
            ret

; ------------------------------------------------------------------ 0176h: a requested tune

start_tune:
            ld a, (D_TPLAY)
            or a
            jp nz, st_latched
            ld a, (D_TREQ)
            ld (D_LATCH), a
st_latched:
            ld a, (D_LATCH)
            or a
            ret z
            push af
            call stop_all
            pop af
            cp $16                  ; 22 or more: none
            ret nc
            ld (D_TPLAY), a
            dec a                   ; its header: the word at 095Ch + 2 (n - 1)
            add a, a
            ld l, a
            ld h, 0
            ld de, D_TUNES
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ex de, hl
            call x2z                ; HL: SI
            ld e, (hl)              ; +0: kept at 5630h
            inc hl
            ld d, (hl)
            inc hl
            ld (D_HDR), de
            ld e, (hl)              ; +2: the instrument table (+ 095Ch)
            inc hl
            ld d, (hl)
            inc hl
            ex de, hl
            ld bc, REL
            add hl, bc
            ld (D_INSTAB), hl
            ex de, hl
            ld a, (hl)              ; +4: the speed; +5 skipped
            inc hl
            ld (D_SPEED), a
            inc hl
            ld ix, D_V0             ; +6: the voices' order lists
            call init_voice
            ld ix, D_V1
            call init_voice
            ld ix, D_V2
            call init_voice
            xor a
            ld (D_762), a
            inc a
            ld (D_ROWS), a
            ld a, $10
            ld (D_764), a
            xor a
            ld (D_GTRANS), a
            ret                     ; (port 61h's speaker routing: nothing on the Next)

; 01E3h: voice IX from the order list's offset at HL (SI; past it after, unless it is 0)
init_voice:
            ld (ix + 5), 1
            ld (ix + 4), 0
            ld (ix + $12), 0
            ld e, (hl)
            inc hl
            ld d, (hl)
            dec hl
            ld a, d
            or e
            ret z                   ; (unused: SI stays)
            inc hl
            inc hl
            push hl
            ld hl, REL              ; BX: the order list
            add hl, de
            push hl
            call x2z
            ld e, (hl)              ; its first pattern (+ 095Ch)
            inc hl
            ld d, (hl)
            ld hl, REL
            add hl, de
            ld (ix + 2), l
            ld (ix + 3), h
            pop hl
            inc hl
            inc hl
            ld (ix + 0), l
            ld (ix + 1), h
            ld (ix + $2D), 1
            pop hl
            ret

; ------------------------------------------------------------------ 020Ch: a voice's tick

voice_update:
            ld a, (ix + $2D)
            or a
            ret z
            ld l, (ix + 2)
            ld h, (ix + 3)
            ld b, a
            call x2z
            ld a, b
            cp 2
            jp z, vu_row            ; (an effect steps every tick)
            ld a, (D_ROWS)
            or a
            jp nz, vu_env
vu_row:
            dec (ix + 5)
            jp z, read_event
            call apply_slide
            call gate_check
vu_env:
            call envelope
            call sweep1
            call sweep2
            call vibrato
            jp apply_arpeggio

; ------------------------------------------------------------------ 023Dh: the pattern's bytes

read_event:
            ld a, (hl)
            inc hl
            or a
            jp m, commands
re_note:                            ; 0244h: a note
            ld (ix + 9), a
            call sp_note
            ld a, (ix + $11)
            ld (ix + 8), a
            ld (ix + $15), 0
            ld a, (ix + $29)
            srl a
            ld (ix + $28), a
            ld a, (ix + $27)
            ld (ix + $26), a
            ld a, (ix + $0B)
            and $0F
            ld (ix + $0C), a
            ld a, (ix + $0B)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (ix + $0D), a
            ld a, (ix + $0E)
            and $0F
            ld (ix + $0F), a
            ld a, (ix + $0E)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (ix + $10), a
re_tie:                             ; 028Eh (and command 8Dh, a tie)
            call store_bx
            ld a, (ix + $0A)
            ld (ix + 5), a
            ret
re_rest:                            ; 0298h: command 8Eh, a rest
            ld (ix + 8), 0
            jp re_tie

; 029Eh
commands:
            cp $E0
            jp nc, cmd_length
            cp $C0
            jp nc, cmd_instrument
            cp $B0
            jp nc, cmd_volume
            cp $A0
            jp nc, cmd_arpeggio
            and $1F                 ; 80h-9Fh: the table at 076Bh
            add a, a
            ld e, a
            ld d, 0
            push hl
            ld hl, cmd_table
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            pop hl
            push de
            ret
cmd_table:
            dw cmd_end_pattern, cmd_slide_up, cmd_slide_down, cmd_release        ; 80h-83h
            dw cmd_arp_off, cmd_sweep1, cmd_sweep2, cmd_sweep_off                ; 84h-87h
            dw cmd_vibrato, cmd_vibrato_off, cmd_noise_off, cmd_noise_on         ; 88h-8Bh
            dw cmd_noise_on, re_tie, re_rest, cmd_offset                         ; 8Ch-8Fh
            dw stop_all, cmd_jump, cmd_effect_end, cmd_drum_a                    ; 90h-93h
            dw read_event, cmd_drum_b, cmd_transpose, cmd_speed                  ; 94h-97h
            dw cmd_bad, cmd_bad, cmd_bad, cmd_bad, cmd_bad, cmd_bad, cmd_bad, cmd_bad  ; 98h-9Fh
; 98h-9Fh: past the original's table (it would jump into its variables); the
; tunes have none (the check would stop here)
cmd_bad:
            ret

cmd_length:                         ; 02BDh: E0h-FFh, the note length
            sub $DF
            ld (ix + $0A), a
            jp read_event

cmd_volume:                         ; 02C5h: B0h-BFh
            sub $B0
            ld (ix + $11), a
            jp read_event

cmd_instrument:                     ; 02CDh: C0h-DFh, a 16-byte instrument
            ld (ix + 4), $40
            sub $C0
            and $1F
            dec a
            add a, a
            add a, a
            add a, a
            ld e, a                 ; (8 bits, then the word doubled)
            ld d, 0
            sla e
            rl d
            push hl
            ld hl, (D_INSTAB)
            push ix                 ; the effect voice: the effects' instruments
            pop bc
            ld a, c
            cp D_V3 & $FF
            jp nz, ci_tab
            ld a, b
            cp D_V3 >> 8
            jp nz, ci_tab
            ld hl, D_EFFINS
ci_tab:
            add hl, de
            call x2z                ; HL: SI
            ld a, (hl)              ; +0: 2Fh marks a noise (drum) instrument
            inc hl
            ld c, a
            ld b, 0
            cp $2F
            jp nz, ci_noise
            ld b, (ix + $2F)
ci_noise:
            ld (ix + $2E), b
            ld a, (hl)
            inc hl
            ld (ix + $2C), a
            ld a, (hl)
            inc hl
            ld (ix + $11), a
            ld a, (hl)
            inc hl
            ld (ix + $0B), a
            ld a, (hl)
            inc hl
            ld (ix + $0E), a
            ld a, (hl)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (ix + $16), a
            ld (ix + $17), a
            ld a, (hl)
            inc hl
            and $0F
            ld (ix + $18), a
            ld (ix + $19), a
            ld a, (hl)
            inc hl
            ld (ix + $13), a
            ld a, (hl)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (ix + $1A), a
            ld (ix + $1B), a
            ld a, (hl)
            inc hl
            and $0F
            ld (ix + $14), a
            ld a, (hl)
            inc hl
            ld (ix + $25), a
            ld a, (hl)
            inc hl
            ld (ix + $26), a
            ld (ix + $27), a
            ld a, (hl)
            inc hl
            ld (ix + $28), a
            add a, a
            ld (ix + $29), a
            ld a, (hl)
            inc hl
            ld (ix + $2A), a
            ld (ix + $2B), a
            ld a, c
            cp $2F
            jp nz, cit_done
            ld a, (hl)              ; a noise instrument's envelope
            inc hl
            ld (D_768), a
            ld a, (hl)
            inc hl
            ld (D_767), a
            ld a, (hl)
            inc hl
            ld (D_765), a
            ld a, (hl)
            ld (D_766), a
cit_done:
            pop hl
            jp read_event

cmd_arpeggio:                       ; 03A5h: A0h-AFh, the table at word 07A2h + 2n
            sub $A0
            add a, a
            ld e, a
            ld d, 0
            push hl
            ld hl, D_ARPTAB
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld (ix + $1C), a
            ld (ix + $1D), h
            pop hl
            ld (ix + $1E), 0
            set 0, (ix + 4)
            jp read_event

; 03C0h
apply_slide:
            ld a, (ix + $12)
            or a
            ret z
            add a, (ix + 9)
            ld (ix + 9), a
            jp sp_note

; 03D0h
apply_arpeggio:
            bit 0, (ix + 4)
            ret z
            ld e, (ix + $1C)        ; SI: the table, + the step
            ld d, (ix + $1D)
            ld a, (ix + $1E)
            inc (ix + $1E)
            add a, e
            ld e, a
            adc a, d
            sub e
            ld d, a
            ex de, hl
            call x2z
            ld a, (hl)
            ex de, hl
            or a
            jp p, set_period
            ld (ix + $1E), 0
            and $7F
            ; (on into set_period)

; 03F2h: the period for the note + A
set_period:
            add a, (ix + 9)
; 03F5h: the period for note A: the word at 0809h + 2 (A + offset + transpose + 7), all in 8 bits
sp_note:
            add a, (ix + $2C)
            ld e, a
            ld a, (D_GTRANS)
            add a, e
            add a, 7
            add a, a
            ld e, a
            ld d, 0
            push hl
            ld hl, D_PERTAB
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ld (ix + 6), e
            ld (ix + 7), d
            bit 2, (ix + 4)
            jp z, sp_done
            ld l, (ix + $22)
            ld h, (ix + $23)
            add hl, de
            ld (ix + 6), l
            ld (ix + 7), h
            ld a, (ix + $24)
            ld (ix + $1F), a
sp_done:
            pop hl
            ret

; 0420h: command 91h, a jump: the order list from the word at HL (+ 095Ch)
cmd_jump:
order_loop:                         ; 0421h
            ld e, (hl)
            inc hl
            ld d, (hl)
            ld hl, REL
            add hl, de              ; BX
            push hl
            call x2z
            ld e, (hl)              ; CX: the pattern (+ 095Ch)
            inc hl
            ld d, (hl)
            ld hl, REL
            add hl, de
            ex de, hl
            pop hl
            inc hl
            inc hl
            ld (ix + 0), l
            ld (ix + 1), h
            ld (ix + 2), e
            ld (ix + 3), d
            ex de, hl
            call x2z
            jp read_event

; 0439h: command 80h, the pattern's end: the next in the order list (0: loop)
cmd_end_pattern:
            ld l, (ix + 0)
            ld h, (ix + 1)
            call x2z
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld a, d
            or e
            jp z, order_loop
            push hl
            ld hl, REL
            add hl, de
            ex de, hl
            pop hl
            call z2x
            ld (ix + 0), l
            ld (ix + 1), h
            ld (ix + 2), e
            ld (ix + 3), d
            ex de, hl
            call x2z
            jp read_event

; 044Fh: the volume's envelope: attack, decay, release
envelope:
            ld a, (ix + $0C)
            or a
            jp z, env_decay
            dec (ix + $16)
            ret nz
            ld a, (ix + $17)
            ld (ix + $16), a
            dec (ix + $0C)
            ld a, (ix + $0D)
            add a, (ix + 8)
            ld (ix + 8), a
            ret
env_decay:
            ld a, (ix + $0F)
            or a
            jp z, env_release
            dec (ix + $18)
            ret nz
            ld a, (ix + $19)
            ld (ix + $18), a
            dec (ix + $0F)
            ld a, (ix + 8)
            sub (ix + $10)
            jp c, env_zero
            ld (ix + 8), a
            ret
env_zero:
            ld (ix + 8), 0
            ret
env_release:
            ld a, (ix + $15)
            or a
            ret z
            dec (ix + $1A)
            ret nz
            ld a, (ix + $1B)
            ld (ix + $1A), a
            ld a, (ix + 8)
            sub (ix + $14)
            jp c, env_zero
            ld (ix + 8), a
            ret

; 04ACh: the early release, at its row (unless a tie comes next)
gate_check:
            ld a, (ix + $13)
            cp (ix + 5)
            ret nz
            ld a, (hl)
            cp $8D
            ret z
            ld (ix + $15), 1
            ld (ix + $12), 0
            res 1, (ix + 4)
            ret

cmd_slide_up:                       ; 04C8h: 81h
            ld (ix + $12), 1
            jp read_event

cmd_slide_down:                     ; 04CFh: 82h
            ld (ix + $12), $FF
            jp read_event

cmd_release:                        ; 04D6h: 83h
            ld a, (hl)
            inc hl
            ld (ix + $13), a
            ld a, (hl)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (ix + $1A), a
            ld (ix + $1B), a
            ld a, (hl)
            inc hl
            and $0F
            ld (ix + $14), a
            jp read_event

cmd_noise_off:                      ; 04F7h: 8Ah (and on into 84h)
            ld a, (ix + $2F)
            cpl
            and (ix + $2E)
            ld (ix + $2E), a
cmd_arp_off:                        ; 04FFh: 84h
            res 0, (ix + 4)
            jp read_event

cmd_sweep1:                         ; 0506h: 85h
            ld a, (hl)
            inc hl
            ld (ix + $20), a
            ld a, (hl)
            inc hl
            ld (ix + $21), a
            ld a, (hl)
            inc hl
            ld (ix + $1F), a
            set 1, (ix + 4)
            jp read_event

cmd_sweep2:                         ; 051Ah: 86h
            ld a, (hl)
            inc hl
            ld (ix + $22), a
            ld a, (hl)
            inc hl
            ld (ix + $23), a
            ld a, (hl)
            inc hl
            ld (ix + $20), a
            ld a, (hl)
            inc hl
            ld (ix + $21), a
            ld a, (hl)
            inc hl
            ld (ix + $24), a
            set 2, (ix + 4)
            jp read_event

cmd_sweep_off:                      ; 0535h: 87h
            res 2, (ix + 4)
            jp read_event

cmd_vibrato:                        ; 053Ch: 88h
            ld a, (hl)
            inc hl
            ld (ix + $25), a
            ld a, (hl)
            inc hl
            ld (ix + $26), a
            ld (ix + $27), a
            ld a, (hl)
            inc hl
            ld (ix + $28), a
            add a, a
            ld (ix + $29), a
            ld a, (ix + 4)
            or $48
            ld (ix + 4), a
            jp read_event

cmd_vibrato_off:                    ; 055Dh: 89h
            res 3, (ix + 4)
            jp read_event

cmd_noise_on:                       ; 0565h: 8Bh (and 8Ch)
            ld a, (hl)              ; (0571h: the noise's envelope)
            inc hl
            ld (D_768), a
            ld a, (hl)
            inc hl
            ld (D_767), a
            ld a, (hl)
            inc hl
            ld (D_765), a
            ld a, (hl)
            inc hl
            ld (D_766), a
            ld a, (ix + $2F)
            or (ix + $2E)
            ld (ix + $2E), a
            jp read_event

; 058Ah: the noise's volume, from the voice that has it on
noise_owner:
            ld a, (D_NBITS)
            ld b, a
            ld de, D_V3 + 8
            ld a, (D_EOWN)
            or a
            ld a, b
            jp nz, no_last
            ld de, D_V2 + 8
            srl a
            jp c, no_found
            ld de, D_V1 + 8
            srl a
            jp c, no_found
            ld de, D_V0 + 8
no_last:
            srl a
            jp c, no_found
            xor a
            ld (D_NVOL), a
            ret
no_found:
            ld a, (de)
            ld (D_NVOL), a
            ld a, (D_765)
            dec a
            ld (D_765), a
            ret p
            xor a
            ld (D_765), a
            ld a, (D_766)
            or a
            ret z
            dec a
            ld (D_766), a
            ld a, (D_768)
            ld e, a
            ld a, (D_767)
            add a, e
            ld (D_767), a
            ret

cmd_offset:                         ; 05D1h: 8Fh, the note offset
            ld a, (hl)
            inc hl
            ld (ix + $2C), a
            jp read_event

cmd_drum_a:                         ; 05DAh: 93h
            ld a, (ix + $2F)
            or (ix + $2E)
            ld (ix + $2E), a
            ld de, $0800
            ld (D_765), de
            ld de, $00E1
            ld (D_767), de
            ld (ix + $1C), $BA      ; the arpeggio at 07BAh
            ld (ix + $1D), $07
            ld (ix + $1E), 0
            set 0, (ix + 4)
            res 1, (ix + 4)
            ld a, $0C
            sub (ix + $2C)
            jp re_note

cmd_drum_b:                         ; 0605h: 95h
            ld a, (ix + $2F)
            cpl
            and (ix + $2E)
            ld (ix + $2E), a
            ld (ix + $20), 6
            ld (ix + $21), 0
            ld (ix + $1F), $0C
            set 1, (ix + 4)
            res 0, (ix + 4)
            xor a
            sub (ix + $2C)
            jp re_note

cmd_transpose:                      ; 0626h: 96h
            ld a, (hl)
            inc hl
            ld (D_GTRANS), a
            jp read_event

cmd_effect_end:                     ; 062Fh: 92h
            xor a
            ld (D_EOWN), a
            ret

cmd_speed:                          ; 0635h: 97h
            ld a, (hl)
            inc hl
            ld (D_SPEED), a
            jp read_event

; 0641h: everything stopped (and command 90h)
stop_all:
            xor a
            ld (D_TREQ), a
            ld (D_TPLAY), a
            ld (D_LATCH), a
            ld (D_NBITS), a
            ld (D_V0 + $2C), a
            ld (D_V1 + $2C), a      ; (twice in the original: voice 2's is left)
            ld (D_V0 + $2D), a
            ld (D_V1 + $2D), a
            ld (D_V2 + $2D), a
            ld (D_V0 + 8), a
            ld (D_V1 + 8), a
            ld (D_V2 + 8), a
            ld (D_V0 + $2E), a
            ld (D_V1 + $2E), a
            ld (D_V2 + $2E), a
            ld (D_NVOL), a
            ld a, $9F               ; all four volumes off
            call sn_out
            ld a, $BF
            call sn_out
            ld a, $DF
            call sn_out
            ld a, $FF
            call sn_out
            ld a, $10
            ld (D_764), a
            ret

; 068Fh: the second kind of pitch sweep (flag 4); 0696h: the first (flag 2)
sweep2:
            bit 2, (ix + 4)
            jp nz, sw_step
            ret
sweep1:
            bit 1, (ix + 4)
            ret z
sw_step:
            dec (ix + $1F)
            jp m, sw_over
            ld e, (ix + $20)
            ld d, (ix + $21)
            bit 7, d
            jp nz, sw_down
            ld a, (ix + 6)
            add a, e
            ld (ix + 6), a
            ld a, (ix + 7)
            adc a, d
            ld (ix + 7), a
            ret
sw_down:
            res 7, d
            ld a, (ix + 6)
            sub e
            ld (ix + 6), a
            ld a, (ix + 7)
            sbc a, d
            ld (ix + 7), a
            ret
sw_over:
            inc (ix + $1F)
            ret

; 06B7h: the vibrato (once the note has sounded its delay, or on a tie)
vibrato:
            dec hl
            ld a, (hl)
            inc hl
            cp $8D
            jp z, vb_go
            ld a, (ix + $0A)
            sub (ix + $25)
            cp (ix + 5)
            jp nc, vb_go
            ret
vb_go:
            ld a, (ix + $26)
            or a
            ret z
            ld a, (ix + $2B)
            or a
            jp z, vb_dir
            dec (ix + $2A)
            jp nz, vb_dir
            ld (ix + $2A), a
            inc (ix + $26)
vb_dir:
            bit 6, (ix + 4)
            jp z, vb_down
            dec (ix + $28)
            jp nz, vb_up
            ld a, (ix + $29)
            ld (ix + $28), a
            res 6, (ix + 4)
            ret
vb_up:
            ld a, (ix + 6)
            add a, (ix + $26)
            ld (ix + 6), a
            ld a, (ix + 7)
            adc a, 0
            ld (ix + 7), a
            ret
vb_down:
            dec (ix + $28)
            jp nz, vb_dn
            ld a, (ix + $29)
            ld (ix + $28), a
            set 6, (ix + 4)
            ret
vb_dn:
            ld a, (ix + 6)
            sub (ix + $26)
            ld (ix + 6), a
            ld a, (ix + 7)
            sbc a, 0
            ld (ix + 7), a
            ret

; 071Bh: a requested effect (at a row's end): a lower number before a higher one playing
start_effect:
            ld a, (D_EREQ)
            or a
            ret z
            cp $13
            ret nc
            ld b, a
            ld a, (D_EOWN)
            or a
            jp z, se_go
            ld c, a
            ld a, b
            cp c
            ret nc
se_go:
            ld a, b
            ld (D_EOWN), a
            ld ix, D_V3
            ld (ix + $2D), 2
            xor a
            ld (D_EREQ), a
            ld (ix + 4), a
            ld (ix + $12), a
            ld (ix + $26), a
            ld (ix + $2C), a
            ld (ix + $13), 1
            ld a, b                 ; its data: the word at 53EAh + 2n
            add a, a
            ld e, a
            ld d, 0
            ld hl, D_EFFTAB
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            call x2z
            jp read_event

; ------------------------------------------------------------------ the AY

; The SN76496's registers (sn_regs) to the AY chips. AY 0's three tones are
; the SN's three: each period n (10 bits, 0 meaning 1024) as p = n * ay_scale
; / 32768 for the AY's clock (the same note: the SN divides its 3.58 MHz by 32
; n, the AY its clock by 16 p), each attenuation through ay_vol_tab. The SN's
; noise voice is AY 1's channel A, noise only, at ay_noise_np (the AY's
; nearest to the SN's clock / 1024) and its own volume. Both in mono, as the
; Tandy's one speaker.
ay_update:
            ld a, $FF               ; AY 0
            ld bc, AY_SELECT
            out (c), a
            ld hl, sn_regs
            xor a                   ; the voice
au_tone:
            ld (au_voice), a
            ld c, (hl)              ; its period
            inc hl
            ld a, (hl)
            inc hl
            and $03
            ld b, a
            or c
            jp nz, au_nz
            ld b, $04               ; (0: 1024)
au_nz:
            push hl
            call ay_period          ; DE = the AY's period
            ld a, (au_voice)
            add a, a
            ld bc, AY_SELECT
            out (c), a
            ld b, AY_DATA >> 8
            out (c), e
            inc a
            ld b, AY_SELECT >> 8
            out (c), a
            ld b, AY_DATA >> 8
            out (c), d
            pop hl
            ld a, (hl)              ; its attenuation
            inc hl
            inc hl
            call ay_vol             ; A = the AY's volume
            ld e, a
            ld a, (au_voice)
            push hl
            ld hl, ay_shown
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld (hl), e              ; (the music screen's bars)
            pop hl
            ld a, (au_voice)
            add a, 8                ; its volume register
            ld bc, AY_SELECT
            out (c), a
            ld b, AY_DATA >> 8
            out (c), e
            ld a, (au_voice)
            inc a
            cp 3
            jp nz, au_tone
            ld a, 7                 ; tones on, noise off
            ld bc, AY_SELECT
            out (c), a
            ld b, AY_DATA >> 8
            ld a, $38
            out (c), a
            ld a, $FE               ; AY 1: the noise
            ld b, AY_SELECT >> 8
            out (c), a
            ld a, 6
            out (c), a
            ld b, AY_DATA >> 8
            ld a, (ay_noise_np)
            out (c), a
            ld b, AY_SELECT >> 8
            ld a, 7                 ; channel A: noise only
            out (c), a
            ld b, AY_DATA >> 8
            ld a, $37
            out (c), a
            ld a, (sn_regs + 14)    ; the noise's attenuation
            call ay_vol
            ld (ay_shown + 3), a
            ld e, a
            ld bc, AY_SELECT
            ld a, 8
            out (c), a
            ld b, AY_DATA >> 8
            out (c), e
            ld a, $FF               ; (AY 0 selected again)
            ld b, AY_SELECT >> 8
            out (c), a
            ret

; A = the AY's volume for the SN attenuation A (BC kept)
ay_vol:
            push hl
            xor $0F
            and $0F
            ld hl, ay_vol_tab
            add a, l
            ld l, a
            adc a, h
            sub l
            ld h, a
            ld a, (hl)
            pop hl
            ret

; DE = (BC * ay_scale + 4000h) >> 15, BC up to 400h (the Next's MUL: D * E -> DE)
ay_period:
            ld hl, (ay_scale)
            ld d, c                 ; C * L
            ld e, l
            mul d, e
            ld (ap_acc), de
            xor a
            ld (ap_acc + 2), a
            ld (ap_acc + 3), a
            ld d, c                 ; + C * H << 8
            ld e, h
            mul d, e
            call ap_add8
            ld d, b                 ; + B * L << 8
            ld e, l
            mul d, e
            call ap_add8
            ld d, b                 ; + B * H << 16
            ld e, h
            mul d, e
            ld a, (ap_acc + 2)
            add a, e
            ld (ap_acc + 2), a
            ld a, (ap_acc + 3)
            adc a, d
            ld (ap_acc + 3), a
            ld a, (ap_acc + 1)      ; + 4000h
            add a, $40
            ld c, a
            ld a, (ap_acc + 2)
            adc a, 0
            ld e, a
            ld a, (ap_acc + 3)
            adc a, 0
            ld d, a
            ld a, c                 ; >> 15: bit 7 of byte 1 on
            rla
            rl e
            rl d
            ret
; ap_acc += DE << 8
ap_add8:
            ld a, (ap_acc + 1)
            add a, e
            ld (ap_acc + 1), a
            ld a, (ap_acc + 2)
            adc a, d
            ld (ap_acc + 2), a
            ld a, (ap_acc + 3)
            adc a, 0
            ld (ap_acc + 3), a
            ret

; all three AYs silent (and the Turbosound's selection working)
ay_silence:
            ld d, $FF
as_chip:
            ld a, d
            ld bc, AY_SELECT
            out (c), a
            ld e, 13
as_reg:
            ld bc, AY_SELECT
            out (c), e
            ld b, AY_DATA >> 8
            ld a, $3F
            ld h, a
            ld a, e
            cp 7
            ld a, 0
            jp nz, as_put
            ld a, h
as_put:
            out (c), a
            dec e
            jp p, as_reg
            dec d
            ld a, d
            cp $FC
            jp nz, as_chip
            ld a, $FF
            ld bc, AY_SELECT
            out (c), a
            ret
