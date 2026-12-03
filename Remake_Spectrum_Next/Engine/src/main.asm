; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; main.asm: the engine that plays the PC version's levels from the player's
; own files, converted by lemconv (../Converter): LEMMINGS.NEX goes in the
; LEMMINGS folder lemconv writes, and reads the game from there. The NEX
; holds none of the game.
;
; Milestone 4: the game, from its menu. The lemmings come out of the trapdoors, walk,
; climb steps, jump, fall, splat, turn at walls, and leave by the exits,
; drown, burn, meet the traps or fall out, as in the original, tick for
; tick; and the player gives them the eight skills with the cursor (keys,
; joystick, or a Kempston mouse once it moves), works the panel (the
; release rate, pause, the nuke, the minimap), and sees who's under the
; cursor on the status line (control.asm). The music and the effects play
; through the PC's Tandy driver (sound.asm). Around the levels, the menus
; (menus.asm, an overlay in pages 6-7): the menu, the access codes, the
; level's preview and the results, with the PC's fades between (fade.asm).
; N and B go to the next level and the one before.
;
; Memory (8K pages; slots are the Z80's 8K windows): see defs.asm.
;
; Assemble with Boriel's zxbasm (pip install zxbasic):
;   zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map

#include "defs.asm"

            org $8000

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
            ld hl, $3D00            ; the ROM's letters, 32-127
            ld de, font
            ld bc, 768
            ldir

; ------------------------------------------------------------------ Layer 2, sprites

            nextreg $68, $80        ; the ULA off
            nextreg $4A, $00        ; black where no layer has a pixel (outside 320x256 too)
            nextreg $4B, $00        ; the sprites' see-through colour: 0
            nextreg $70, $10        ; Layer 2 320x256 8-bit, palette offset 0
            nextreg $12, L2_BANK
            nextreg $16, 0
            nextreg $71, 0
            nextreg $17, 0
            nextreg $1C, $0F        ; every clip window from its start
            nextreg $18, 0
            nextreg $18, 159
            nextreg $18, 0
            nextreg $18, 255
            nextreg $19, 0          ; the sprites': all of the screen
            nextreg $19, 255
            nextreg $19, 0
            nextreg $19, 255
            nextreg $15, $03        ; sprites over the border, visible, on top of Layer 2
            nextreg $43, $10
            call set_palettes
            call cls
            ld bc, LAYER2_PORT
            ld a, $02
            out (c), a
            call sprites_init
            call copper_init

; ------------------------------------------------------------------ the joysticks, the timer

            ld a, $05               ; both joysticks as Mega Drive pads (a Kempston stick reads the same)
            call get_reg
            and $05
            or $6A
            nextreg $05, a
            ld a, $11               ; the clock follows the video timing (NextReg 11h bits 2-0)
            call get_reg
            and $07
            add a, a
            ld e, a
            ld d, 0
            ld hl, steps_vga
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld (step_vga), hl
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
            ld a, $11               ; the music and the effects (none without MUSIC/DRIVER.BIN)
            call get_reg
            and $07
            call snd_init

; ------------------------------------------------------------------ the lemmings, then the levels

            ld ix, lem_name         ; LEMMINGS.BIN: the frames become sprite patterns, the panel goes on the screen
            ld a, LEM_PAGE
            ld b, 10
            call load_file
            jp c, no_files
            call make_patterns
            call boom_patterns
            call panel_draw
            call panel_save
            ld ix, extra_name       ; EXTRA.BIN: the masks, the digits, the letters, the particles
            ld a, EXTRA_PAGE
            ld b, 3
            call load_file
            jp c, no_files
            ld a, EXTRA_PAGE        ; its header's first items
            nextreg $57, a
            ld hl, WINDOW + 32
            ld de, ext_masks
            ld bc, 10
            ldir
            ld a, (WINDOW + 48)
            ld (ext_bomb), a
            ld a, (WINDOW + 52)
            ld (ext_font), a
            ld a, (WINDOW + 54)
            ld (ext_parts), a
            ld hl, (WINDOW + 56)    ; the particles' 16 colours
            call ext_item
            ex de, hl
            ld de, ov_cols
            ld bc, 16
            ldir
            ld a, (start_level)     ; (the tests: straight into a level)
            cp 120
            jp c, play_level
            xor a                   ; the menu
go_screens:
            call screens
            jp nc, level_begin
play_level:
            call level_load
            jp c, no_files
level_begin:
            call set_palettes       ; (black until it's drawn, then faded in)
            ld hl, fade_level
            call fade_black
            call control_start
            call view_full
            call sprites_init
            call status_full
            call panel_start
            ld hl, fade_level
            call fade_in
            ld hl, (vframes)
            ld (next_tick), hl
main_loop:
            call wait_frame
            call read_keys
            call read_mouse
            call cursor_move
            call cursor_show
            call handle_input
            ld a, (keys_hit)
            and K_NEXT
            jp nz, ml_next
            ld a, (keys_hit)
            and K_BACK
            jp nz, ml_back
            ld hl, (vframes)        ; a game tick every 5 VGA frames
            ld de, (next_tick)
            or a
            sbc hl, de
            jp m, ml_done
            ld a, h                 ; (far behind: catch up no more than this)
            or a
            jp nz, ml_resync
            ld a, l
            cp 15
            jp c, ml_tick
ml_resync:
            ld hl, (vframes)
            ld (next_tick), hl
ml_tick:
            ld hl, (next_tick)
            ld de, 5
            add hl, de
            ld (next_tick), hl
            ld a, (over)
            or a
            jp nz, ml_over
            call game_tick          ; (a change to the terrain takes last tick's digits and particles away first)
            call ov_restore         ; (then they're taken away, and drawn again straight after: no flicker)
            call objects_redraw     ; (put together off the screen: any time)
            call ov_draw
            call below_view         ; the scroll and the sprites while the beam is below the view
            call edge_scroll        ; (a scroll takes them away first)
            call sprites_update
            call status_update
            call frame_done
ml_done:
            jp main_loop
ml_over:
            call ov_restore
            call below_view
            call edge_scroll
            ld hl, over_wait        ; (the level is over: the results half a second on,
            inc (hl)                ; where the PC fades out)
            ld a, (hl)
            cp 7
            jp c, ml_done
            ld (hl), 0
            ld hl, fade_level       ; faded out, then the results
            call fade_out
            ld a, 1
            jp go_screens
ml_next:
            ld a, (level)
            inc a
            cp 120
            jp c, play_level
            xor a
            jp play_level
ml_back:
            ld a, (level)
            sub 1
            jp nc, play_level
            ld a, 119
            jp play_level

; the menus' screens (menus.asm, the overlay): A = 0 the menu, 1 the
; results; back with the level to play in A, loaded (NC) or to be (C)
screens:
            push af
            call ov_on
            pop af
            call scr_main
            push af
            ld a, $FF               ; (the game's windows mapped afresh)
            ld (win0), a
            ld (win1), a
            pop af
            ret

; the overlay's pages in slots 2-3, MENU.BIN's in 0-1
ov_on:
            nextreg $52, OV_PAGE0
            nextreg $53, OV_PAGE0 + 1
            nextreg $50, MENU_PAGE
            nextreg $51, MENU_PAGE + 1
            ret

; level_load for the overlay (its pages back after: the level's style uses slots 2-3)
ov_level_load:
            call level_load
            push af
            call ov_on
            pop af
            ret

; no files: a red border, and a word on the screen
no_files:
            ld de, 8
            ld b, 8
            ld a, UI_TEXT
            call at
            call pr
            db "Can't read the files: put LEMMINGS.NEX in", 0
            ld de, 8
            ld b, 18
            ld a, UI_TEXT
            call at
            call pr
            db "the LEMMINGS folder that lemconv wrote.", 0
nf_stop:
            jp nf_stop

; A = NextReg A, with interrupts on (the timer's interrupt reads NextRegs too)
get_reg_di:
            di
            call get_reg
            ei
            ret

; A = NextReg A
get_reg:
            ld bc, REG_SELECT
            out (c), a
            inc b
            in a, (c)
            ret

; wait for the beam to be just below the view (video lines 156-179: Layer 2's
; rows 188-211, the line being Layer 2's row - 32), so that what changes on
; the screen next (the scroll, the sprites) is done before it's back at the
; view's first row (line -4: about 9 ms at 50 Hz, 6 ms at 60 Hz)
below_view:
            ld a, $1E               ; the line's top bit: none past 255
            call get_reg_di
            and 1
            jp nz, below_view
            ld a, $1F
            call get_reg_di
            cp PANEL_TOP - COP_LINE
            jp c, below_view
            cp PANEL_TOP - COP_LINE + 24
            jp nc, below_view
            ret

; a tick is done (the test's model counts them here)
frame_done:
            ret

; ------------------------------------------------------------------ the cursor

; the keys move it 2 pixels a frame (4 with Symbol Shift), the mouse as it moves
cursor_move:
            ld a, (keys_held)
            ld c, a
            ld b, 2
            and K_FAST
            jp z, cm_slow
            ld b, 4
cm_slow:
            ld hl, (cur_x)
            ld a, (mouse_dx)        ; x
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            add hl, de
            ld e, b
            ld d, 0
            bit 2, c                ; K_LEFT
            jp z, cm_r
            or a
            sbc hl, de
cm_r:
            bit 3, c                ; K_RIGHT
            jp z, cm_xclip
            add hl, de
cm_xclip:
            ld de, 0
            call smax
            ld de, 319
            call smin
            ld (cur_x), hl
            ld a, (cur_y)           ; y
            ld l, a
            ld h, 0
            ld a, (mouse_dy)
            ld e, a
            add a, a
            sbc a, a
            ld d, a
            add hl, de
            ld e, b
            ld d, 0
            bit 0, c                ; K_UP
            jp z, cm_d
            or a
            sbc hl, de
cm_d:
            bit 1, c                ; K_DOWN
            jp z, cm_yclip
            add hl, de
cm_yclip:
            ld de, VIEW_TOP
            call smax
            ld de, PANEL_TOP + 39
            call smin
            ld a, l
            ld (cur_y), a
            ret

; the view scrolls 8 pixels a tick with the cursor at the screen's left or
; right edge, over the view (as 4085h: 16 with the right mouse button)
edge_scroll:
            ld hl, (scroll_to)      ; a click on the minimap
            ld a, h
            or l
            jp z, es_edge
            ld de, 0
            ld (scroll_to), de
            call scroll_clamp
            jp view_scroll
es_edge:
            ld a, (cur_y)
            cp PANEL_TOP + 24
            ret nc
            ld b, 8
            ld a, (btns)
            and 2
            jp z, es_slow
            ld b, 16
es_slow:
            ld e, b
            ld d, 0
            ld hl, (cur_x)
            ld a, h
            or l
            jp z, es_left
            ld bc, 319
            or a
            sbc hl, bc
            ret nz
            ld hl, (scroll)
            add hl, de
            ld de, (scroll_hi)
            call smin
            jp view_scroll
es_left:
            ld hl, (scroll)
            or a
            sbc hl, de
            ld de, (scroll_lo)
            call smax
            jp view_scroll

; ------------------------------------------------------------------ the status line

; the status line's rows black, and all of it drawn on the next update
status_full:
            ld hl, 0
            ld de, 320
            ld b, PANEL_TOP
            ld c, 16
            xor a
            call fill_rect
            jp status_start

; the play state the player's part starts each level with (level_init 03E7h, 39CEh)
control_start:
            ld hl, ctl_vars
            ld b, ctl_end - ctl_vars
cs_clear:
            ld (hl), 0
            inc hl
            djnz cs_clear
            ld a, 2
            ld (sel_skill), a
            inc a
            ld (sel_shown), a
            ld a, $FF
            ld (pan_shown), a
            ld hl, pan_shown
            ld de, pan_shown + 1
            ld bc, 9
            ldir
            ld hl, lem_tab
            ld (cand), hl
            ld (free_ptr), hl
            ld (busy_ptr), hl
            ld a, (nuke_clock)      ; (no nuke on a first press)
            sub 100
            ld (nuke_last), a
            ld a, $FF               ; the start sequence (sounds, trapdoors, music)
            ld (seq_on), a
            jp snd_stop

#include "text.asm"
#include "sys.asm"
#include "game.asm"
#include "skills.asm"
#include "terrain.asm"
#include "control.asm"
#include "overlay.asm"
#include "level.asm"
#include "view.asm"
#include "sound.asm"
#include "fade.asm"
#include "../../Viewer/src/tandy.asm"
#include "../build/tables.asm"

; ------------------------------------------------------------------ variables

start_level: db $FF                 ; (the tests' way straight into a level; FFh: the menu)
level:      db 0
; the timer, the keys, the mouse (sys.asm)
step_vga:   dw 0
acc_vga:    dw 0
vframes:    dw 0
ctc1_last:  db 0
; the sound (sound.asm, and the viewer's tandy.asm)
drv_name:   db "MUSIC/DRIVER.BIN", 0
drv_ok:     db 0                    ; 1: DRIVER.BIN was read
snd_eff:    db 0                    ; the effect asked for (0: none)
snd_tune_q: db 0                    ; the tune asked for (0: none)
snd_stop_q: db 0                    ; 1: stop everything
tune_n:     db 0                    ; [1F6C] the tune counter, 0-16
tune_next:  db 0                    ; [1F6D] FFh: the last level was passed (the next tune)
seq_on:     db 0                    ; FFh: the start sequence runs ([004E] bit 2)
special:    db 0                    ; the level's special picture, 1-4 (0: none)
rating:     db 0
rating_n:   db 0
sn_latch:   db 0
sn_regs:    dw 0, 15, 0, 15, 0, 15, 0, 15   ; the SN76496's eight registers (silent)
au_voice:   db 0
ay_shown:   ds 4                    ; the AY volumes last set: tones A-C, the noise
ap_acc:     ds 4
ay_scale:   dw 32768
ay_noise_np: db 31
next_tick:  dw 0
over_wait:  db 0
snd_opt:    db 3                    ; [25A7h] 0 no sound, 1 the effects, 3 the music too (the menu's)
fd_list:    dw 0                    ; the fades (fade.asm)
fd_out:     db 0
fo_slots:   ds 4                    ; slots 0-3's pages while a file is read
sk_rows:    ds 8
sk_caps:    db 0
keys_held:  db 0
keys_hit:   db 0
keys2_held: dw 0                    ; 1-8, then 9, 0, Z, X, H, K
keys2_hit:  dw 0
sk_2:       dw 0
mouse_lx:   db 0
mouse_ly:   db 0
mouse_dx:   db 0
mouse_dy:   db 0
mouse_seen: db 0
mouse_on:   db 0
mouse_btn:  db 0
cur_x:      dw 160
cur_y:      db 100
; the files
lf_page:    db 0
file_handle: db 0
lem_name:   db "GFX/LEMMINGS.BIN", 0
extra_name: db "GFX/EXTRA.BIN", 0
menu_name:  db "GFX/MENU.BIN", 0     ; (the menus' too: esxDOS reads a name from here, not slots 0-3)
menubg_name: db "GFX/MENUBG.BIN", 0
prevbg_name: db "GFX/PREVBG.BIN", 0
title_name: db "GFX/TITLE.BIN", 0
titlex_name: db "GFX/TITLEX.BIN", 0
map_name:   db "LEVELS/L000.MAP", 0
sty_name:   db "GFX/STYLE0.BIN", 0
cur_style:  db $FF
sty_keep:   db 0                    ; the style's first page kept (its pages before are not)
sl_min:     dw 0
; the play state (the original's DS variables in brackets)
tick:       db 0                    ; [0052] ticks since the level started
open:       db 0                    ; [0055] FFh: the trapdoors are open
rel_count:  db 0                    ; [0048] ticks to the next release
rel_int:    db 0                    ; [0049] the release interval
rel_rate:       db 0                    ; [0067] the release rate
rel_rate_min:   db 0                    ; [0064] the level's own
total:      db 0                    ; [0047] lemmings
released:   db 0                    ; [0043]
lems_out:   db 0                    ; [0045] still out
saved:      db 0                    ; [0046]
to_save:    db 0                    ; [0044]
over:       db 0                    ; [004F] FFh: the level is over
clock:      dw 0                    ; seconds, minutes
clock_div:  db 0                    ; [0085] ticks to the next second
skills:     ds 8
scroll:     dw 0                    ; the level's x at the screen's left ([0000])
scroll_lo:  dw SCROLL_MIN           ; the level's scroll range (MAP CAh, CCh)
scroll_hi:  dw SCROLL_MAX
drop_pts:   ds 16                   ; [0E98] the four drop points (x, y)
title:      ds 32
level_pal:  ds 32
level_pal6: ds 48                   ; (VGA 6-bit, for the fades)
; the player's part (control.asm), cleared at each level's start
ctl_vars:
mx:         dw 0                    ; [0010] the original's mouse
my:         dw 0                    ; [0012]
btns:       db 0                    ; [0014] bit 0 left, bit 1 right
paused:     db 0                    ; [002B] FFh: paused
pause_tick: db 0                    ; [0053]
sel_skill:  db 0                    ; [0082] 2 climber ... 9 digger
sel_shown:  db 0                    ; [0083]
c84:        db 0                    ; [0084]
pan_shown:  ds 10                   ; [0065, 0068 ...] each slot's number shown
pan_c:      ds 10                   ; [0066, 0069 ...] its count to showing a new one
latch61:    db 0                    ; [0061] the left button's assignment, once a press
latch62:    db 0                    ; [0062] the panel's button, once a press
under_n:    db 0                    ; [0063] lemmings under the cursor
sel_idx:    db 0                    ; [005E]
busy_idx:   db 0                    ; [0060]
free_idx:   db 0                    ; [005F]
name_on:    db 0                    ; [001A]
nuke:       db 0                    ; [004B]
nuke_idx:   db 0                    ; [004C]
scroll_to:  dw 0                    ; the minimap's click, for the next tick
ov_n:       dw 0                    ; the overlay's pixels
ctl_end:
cand:       dw 0                    ; [0058] the lemming chosen
busy_ptr:   dw 0                    ; [005C]
free_ptr:   dw 0                    ; [005A]
nuke_clock: db 0                    ; [1FD3]
nuke_last:  db 0                    ; [1FD4]
c69         EQU pan_c + 1           ; [0069] the release rate's
pan_drawn:  ds 10                   ; the numbers on the panel now
fl_px:      dw 0
fl_py:      dw 0
fl_bx:      dw 0
fl_by:      dw 0
pn_x:       dw 0
pn_units:   db 0
st_text:    ds 40                   ; the status line (the original's DS:2083)
st_shown:   ds 40
mm_slice:   db 0
mm_j:       db 0
mm_count:   ds 20
mm_bx:      dw 0
; EXTRA.BIN
ext_masks:  ds 10                   ; bash r, bash l, mine r, mine l, explosion (words)
ext_bomb:   db 0
ext_font:   db 0
ext_parts:  db 0
ov_cols:    ds 16
; the terrain's changes (terrain.asm), the overlay (overlay.asm)
ci_x:       dw 0
ci_row:     dw 0
ci_wh:      dw 0
ci_src:     dw 0
ci_cx:      dw 0
er_any:     db 0
rr_x:       dw 0
rr_w:       db 0
rr_h:       db 0
rr_r0:      db 0
rr_c0:      dw 0
bi_page:    db 0
ov_c:       db 0
ov_sm:      dw 0
ovd_src:    dw 0
ovd_x:      dw 0
ovd_y:      dw 0
boom_n:     db 0
bs_spr:     db 0
bs_q:       db 0
bs_x:       dw 0
bs_y:       dw 0
bs_qx_:     dw 0
bs_qy_:     dw 0
; terrain_px's last column
tp_last:    dw $FFFF
tp_base:    dw 0
tp_page:    db 0
win0:       db $FF                  ; the pages in slots 0 and 1
win1:       db $FF
; drawing
fr_c:       db 0
rd_x:       dw 0
rd_w:       dw 0
rd_cx:      dw 0
rd_end:     dw 0                    ; (the next chunk's first column)
rd_left:    dw 0
rd_rows:    dw 0
ob_x0:      dw 0
ob_n:       dw 0
ob_skip:    db 0
ob_rows_n:  db 0
ob_j:       db 0
ob_h:       db 0
ob_src:     dw 0
or_x:       dw 0
or_rows:    dw 0
mp_h:       db 0
su_n:       db 0
su_x:       dw 0
su_top:     dw 0
su_item:    dw 0
su_y8:      db 0
st_last:    db 0
tx_x:       dw 0
tx_y:       db 0
tx_fg:      db UI_TEXT
tx_bg:      db UI_BG
num_buf:    ds 6
spr_last:   ds NUM_LEMS * 3         ; each lemming's pattern as last made: item, top row
sty_hdr:    ds 1024                 ; STYLEn.BIN's header
obj_tab:    ds 32 * OBJ
lem_tab:    ds NUM_LEMS * LREC
font:       ds 768
code_end:

; ------------------------------------------------------------------ the overlay (pages 6-7)

            org $4000
#include "menus.asm"

            org $DF00
vectors:    dw other_isr, other_isr, other_isr, ctc_isr     ; line, UART 0 Rx, UART 1 Rx, CTC 0
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 1-4
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 5-7, ULA
            dw other_isr, other_isr, other_isr, other_isr   ; UART 0 Tx, UART 1 Tx, (spare)
vectors_end:

            end start
