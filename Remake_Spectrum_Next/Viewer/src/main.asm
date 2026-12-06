; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; main.asm: the viewer and player for the PC version's graphics (VGA) and
; music (the Tandy 1000 driver, on the Next's AY chips), the first step of
; a remake for the Next. Keys 1-6 choose the screen: the 120 levels, the
; lemmings' animations and the skill panel, the 5 styles' terrain pieces and
; objects, the 4 special pictures, and the 21 tunes and 18 sound effects.
;
; Memory (8K pages; slots are the Z80's 8K windows):
;   slots 0, 1  0000h  the ROM (esxDOS's calls need it); an item bank's pages being read
;   slots 2-4   4000h  the Tandy driver's block (pages 16-18: LEM_GFX/DRIVER.BIN, tandysnd.dat as the game loads it)
;   slots 5, 6  A000h  this code: the vectors at DF00h, the stack below
;   slot 7      E000h  the window onto Layer 2, the level buffer, a file as it loads
;
;   pages 16-18  the driver           pages 40-60  STYLEn.BIN (one style at a time)
;   pages 20-29  Layer 2 (320x256)    pages 61-92  the level buffer (1600 x 160)
;   pages 30-39  LEMMINGS.BIN
;
; Assemble with Boriel's zxbasm (pip install zxbasic):
;   zxbasm --zxnext src/main.asm -o build/main.bin
; It includes the converter's tables from build/ (tools/convert.py).

#include "defs.asm"

            org $A000

start:
            di
            ld sp, STACK_TOP
            nextreg $07, 3          ; 28 MHz
            xor a
            out ($FE), a
            ld bc, $7FFD            ; the 48K BASIC ROM at 0000h, as esxDOS calls need (and its letters)
            ld a, $10
            out (c), a
            ld b, $1F
            ld a, $04
            out (c), a
            nextreg $50, $FF
            nextreg $51, $FF
            nextreg $52, DRV_PAGE
            nextreg $53, DRV_PAGE + 1
            nextreg $54, DRV_PAGE + 2
            ld hl, $3D00            ; the ROM's letters, 32-127
            ld de, font
            ld bc, 768
            ldir

; ------------------------------------------------------------------ Layer 2, 320x256

            nextreg $15, $00        ; sprites off
            nextreg $68, $80        ; the ULA off: Layer 2 alone
            nextreg $4A, $02        ; the screen's dark blue (ui_cols F0h) where Layer 2 has no pixel: the border round 320x256 (pal_set never makes Layer 2's transparent E3h)
            nextreg $70, $10        ; Layer 2 320x256 8-bit, palette offset 0
            nextreg $12, L2_BANK
            nextreg $16, 0
            nextreg $71, 0
            nextreg $17, 0
            nextreg $1C, $01
            nextreg $18, 0
            nextreg $18, 159
            nextreg $18, 0
            nextreg $18, 255
            nextreg $43, $10        ; Layer 2's first palette
            call ui_palette
            call cls
            ld bc, LAYER2_PORT
            ld a, $02
            out (c), a

; ------------------------------------------------------------------ the joysticks, the AY

            ld a, $05               ; both joysticks as Mega Drive pads (a Kempston stick reads the same)
            call get_reg
            and $05
            or $6A
            nextreg $05, a
            ld a, $08               ; Turbosound on (the AYs' selection works)
            call get_reg
            or $02
            nextreg $08, a
            ld a, $09               ; AYs 0 and 1 in mono, as the Tandy's one speaker
            call get_reg
            or $60
            nextreg $09, a
            call ay_silence

; ------------------------------------------------------------------ the timer

            ld a, $11               ; the clock follows the video timing (NextReg 11h bits 2-0)
            call get_reg
            and $07
            ld (timing), a
            ld e, a
            ld d, 0
            ld hl, ay_noise
            add hl, de
            ld a, (hl)
            ld (ay_noise_np), a
            ex de, hl
            add hl, hl
            ex de, hl
            ld hl, steps_vga
            call word_at
            ld (step_vga), hl
            ld hl, steps_tandy
            call word_at
            ld (step_tandy), hl
            ld hl, ay_scales
            call word_at
            ld (ay_scale), hl

            ld a, vectors >> 8      ; hardware IM2, the vectors at DF00h
            ld i, a
            im 2
            nextreg $C0, $01
            nextreg $C4, $00
            nextreg $C5, $01        ; CTC channel 0 only
            nextreg $C6, $00
            nextreg $C8, $FF
            nextreg $C9, $FF
            nextreg $CA, $FF
            ld bc, CTC0
            ld a, $03
            out (c), a
            out (c), a
            ld a, $A7               ; interrupt on, timer, prescaler 256, time constant follows
            out (c), a
            ld a, CTC_TC
            out (c), a
            ld bc, CTC1             ; channel 1 counts channel 0's periods
            ld a, $03
            out (c), a
            out (c), a
            ld a, $45
            out (c), a
            xor a
            out (c), a
            in a, (c)
            ld (ctc1_last), a
            ei

; ------------------------------------------------------------------ the files, then the screens

            ld ix, drv_name         ; DRIVER.BIN: the music driver, into pages 16-18 (until
            ld a, DRV_PAGE          ; it's there, step_drv is 0 and the timer never ticks it)
            ld b, 3
            call load_file
            jr c, no_driver         ; (none: no music, and the music screen says so)
            ld a, 1
            ld (drv_ok), a
            xor a                   ; the driver at a VGA display's rate
            call set_drv_rate
            di
            call drv_stop           ; (as the game: AH=2 before anything plays)
            ei
no_driver:
            ld ix, lem_name         ; LEMMINGS.BIN: the lemmings, the panel, colours 0-6
            ld a, LEM_PAGE
            ld b, 10
            call load_file
            ld a, LEM_PAGE
            nextreg $57, a
            ld hl, WINDOW
            ld de, lem_hdr
            ld bc, 256
            ldir
            ld hl, lem_hdr + 4
            ld de, fixed_pal
            ld bc, 21
            ldir
            xor a
            call style_load
            ld a, (start_screen)
            call screen_set
main_loop:
            call wait_frame
            call read_keys
            ld a, (keys_hit + 1)    ; 1-6: K_1 << n, bits 1-6 of the high byte
            rra
            and $3F
            jp z, ml_update
            ld b, 0
ml_find:
            rra
            jp c, ml_got
            inc b
            jp ml_find
ml_got:
            ld a, b
            call screen_set
ml_update:
            call screen_update
            call frame_done
            jp main_loop

; HL = the word at HL + DE
word_at:
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ret

; A = NextReg A
get_reg:
            ld bc, REG_SELECT
            out (c), a
            inc b
            in a, (c)
            ret

; a screen is up (the test's model records it here)
frame_done:
            ret

#include "sys.asm"
#include "gfx.asm"
#include "screens.asm"
#include "tandy.asm"
#include "../build/tables.asm"

; ------------------------------------------------------------------ variables

start_screen: db 0                  ; (the test's way to another first screen)
timing:     db 0                    ; NextReg 11h's video timing
; the timer (sys.asm)
step_vga:   dw 0                    ; each CTC period in 65536ths of a VGA frame
step_tandy: dw 0                    ; ... of a Tandy 1000's frame
step_drv:   dw 0                    ; ... of the driver's tick (one of those two)
acc_vga:    dw 0
acc_drv:    dw 0
vframes:    dw 0                    ; the VGA frames (70.086 a second)
dticks:     dw 0                    ; the driver's ticks
drv_tandy:  db 0                    ; 1: the driver at 59.923 a second
ctc1_last:  db 0
ci_n:       db 0
; the keys
sk_rows:    ds 8
sk_caps:    db 0
keys_held:  dw 0
keys_hit:   dw 0
rep_count:  db 0
; the files
lf_page:    db 0
file_handle: db 0
lt_addr:    dw 0
lt_len:     dw 0
lf_addr:    dw 0                    ; where the next 1K of a file goes
drv_name:   db "LEM_GFX/DRIVER.BIN", 0
drv_ok:     db 0                    ; 1: DRIVER.BIN was read
lem_name:   db "LEM_GFX/LEMMINGS.BIN", 0
sty_name:   db "LEM_GFX/STYLE0.BIN", 0
spec_name:  db "LEM_GFX/SPEC0.BIN", 0
lvl_name:   db "LEM_GFX/L000.LVL", 0
cur_style:  db $FF                  ; the style in pages STY_PAGE on (FFh: none)
; the AY (tandy.asm)
sn_latch:   db 0
sn_regs:    dw 0, 15, 0, 15, 0, 15, 0, 15   ; the SN76496's eight registers (silent)
au_voice:   db 0
ay_shown:   ds 4                    ; the AY volumes last set: tones A-C, the noise
ap_acc:     ds 4
ay_scale:   dw 32768
ay_noise_np: db 31
; drawing (gfx.asm)
fr_c:       db 0
bx_col:     db 0
cb_x:       dw 0
cb_y:       dw 0
cb_w:       dw 0
cb_h:       dw 0
cb_t:       dw 0
gp_cust:    dw 0
gp_base:    db 0
tx_x:       dw 0
tx_y:       db 0
tx_fg:      db UI_TEXT
tx_bg:      db UI_BG
num_buf:    ds 6
it_bank:    db 0
it_page:    db 0
it_w:       db 0
it_h:       db 0
it_src:     dw 0
bl_x:       dw 0
bl_y:       dw 0
bl_z:       db 1
bl_flip:    db 0
bl_opaque:  db TRANSP
bl_src:     dw 0
bl_cols:    db 0
bl_rows:    db 0
bl_cx:      dw 0
bl_zx:      db 0
bl_zy:      db 0
bl_v:       db 0
ls_x:       dw 0
ls_dx:      dw 0
lp_x:       dw 0
lp_y:       dw 0
lp_mode:    db 0
ld_base:    dw 0
lb_flags:   db 0
lb_id:      db 0
fixed_pal:  ds 21                   ; colours 0-6 (VGA 6-bit RGB)
spec_pal:   ds 24                   ; the special picture's 8
lem_hdr:    ds 256                  ; LEMMINGS.BIN's header
sty_hdr:    ds 1024                 ; STYLEn.BIN's
lvl_rec:    ds 2048                 ; the level (L000.LVL ...)
font:       ds 768
code_end:

            org $DF00
vectors:    dw other_isr, other_isr, other_isr, ctc_isr     ; line, UART 0 Rx, UART 1 Rx, CTC 0
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 1-4
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 5-7, ULA
            dw other_isr, other_isr, other_isr, other_isr   ; UART 0 Tx, UART 1 Tx, (spare)
vectors_end:

            end start
