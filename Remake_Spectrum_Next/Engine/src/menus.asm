; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; menus.asm: the screens between the levels, as the PC's: the menu (4401h)
; with its blinking eyes, its scroller and its signs; the access code's
; entry (4967h), the input type (4A01h), the level's preview (4566h), and
; the results after a level (46EBh) with its access code, or the
; congratulations after the last.
;
; They're the overlay: assembled at 4000h, kept in pages 6 and 7 (bank 3),
; and run with those in slots 2-3 and GFX/MENU.BIN (pages 38-39) in slots
; 0-1 (screens, in main.asm, maps them). The PC draws them at 640 x 350 in
; 16 colours; here it's Layer 2 at 640 x 256, 4 bits a pixel, the same
; picture squeezed as a monitor shows it. lemconv made them from the
; player's game (Converter/FORMAT.md): TITLE.BIN the menu's screen,
; TITLEX.BIN what moves on it, MENUBG.BIN and PREVBG.BIN the backgrounds,
; MENU.BIN the colours, the letters (16 x 12) and the game's own text.
;
; Keys: 1 (or Space, fire, a mouse button) plays, 2 the access code, 3 the
; music and effects (on, effects only, off), 4 the input type, up and down
; the rating; Caps + Space (Break) leaves the game. On the preview and the
; results Space, fire or the left mouse button goes on, and Enter, fire 2,
; the right button or Break to the menu.

MN          EQU $0000               ; MENU.BIN (slots 0-1)
MN_TEXT     EQU MN + 4              ; the text's pieces (words, from MENU.BIN's start)
MN_CODE     EQU MN + 128            ; the access code's 10 letters
MN_CBYTE    EQU MN + 138            ; and its other byte
MN_SEE      EQU MN + 139            ; a colour none of the 16 is (Layer 2's see-through)
MN_PAL6     EQU MN + 144            ; 16 colours, VGA 6-bit
MN_ROWS     EQU MN + 224            ; the screen's line for each of the PC's text rows
MN_FONT     EQU MN + 256            ; the letters ! to ~, 8 columns of 12 bytes each

T_TIMEUP    EQU 0                   ; (the pieces, as MENU.BIN's list has them)
T_RESCUED   EQU 2
T_MENU      EQU 3                   ; + the input: 0 mouse, 1 joystick, 2 keys
T_RETRY     EQU 6
T_CODE      EQU 9
T_NEXT      EQU 10
T_RATING    EQU 13                  ; + 0-8
T_CONGRATS  EQU 22
T_CONT      EQU 23
F_RESCUED   EQU 26                  ; the numbers' places in the text
F_NEEDED    EQU 27
F_LEVEL     EQU 28
F_CODE      EQU 29
T_SCROLL    EQU 30
T_PREVIEW   EQU 32
F_PNUM      EQU 33
F_PTITLE    EQU 34
F_PLEMS     EQU 35
F_PSAVE     EQU 36
F_PRATE     EQU 37
F_PTIME     EQU 38
F_PS        EQU 39
F_PRATING   EQU 40
T_RNAMES    EQU 41
T_ENTER     EQU 42
F_ENTER     EQU 43
T_CODEOK    EQU 44
F_CLEVEL    EQU 45
F_CRATING   EQU 46
T_BADCODE   EQU 47
T_INPUT     EQU 48
T_MOUSE     EQU 49

G_ICON      EQU 10                  ; TITLEX.BIN's groups: 0-9 the eyes, then these
G_RATING    EQU 11
G_LEND      EQU 12
G_REND      EQU 13
G_REEL      EQU 14

U_GO        EQU 1                   ; ui_hit: Space, M, fire, the left button
U_BACK      EQU 2                   ; Enter, Break, fire 2, the right button
U_MOUSE     EQU 4                   ; any mouse button

; ------------------------------------------------------------------ in and out

; A = 0 the menu, 1 the results: then the level to play in A, loaded (NC),
; or to be loaded (C: without the files, no screens)
scr_main:
            push af
            nextreg $15, $02        ; no sprites
            nextreg $62, 0          ; the copper stopped, Layer 2 not scrolled
            nextreg $16, 0
            nextreg $71, 0
            ld hl, scr_fade         ; (black)
            call fade_black
            nextreg $70, $20        ; 640 x 256, 4 bits a pixel
            ld a, (drv_ok)          ; (no music without the driver)
            or a
            jp nz, sm_snd
            ld a, (snd_idx)
            cp 2
            jp c, sm_snd
            ld a, 1
            ld (snd_idx), a
            ld (snd_opt), a
sm_snd:
            ld a, (in_set)          ; the input's words: a mouse's once it has moved
            or a
            jp nz, sm_in
            ld a, (mouse_on)
            or a
            jp z, sm_in
            xor a
            ld (in_type), a
sm_in:
            ld ix, menu_name
            ld a, MENU_PAGE
            ld b, 2
            call load_file
            jp c, sm_nofiles
            ld a, (code_byte)       ; (the access code's byte: the game's, until a code changes it)
            inc a
            jp nz, sm_cb
            ld a, (MN_CBYTE)
            ld (code_byte), a
sm_cb:
            ld a, (MN_SEE)
            nextreg $14, a
            pop af
            or a
            jp nz, sm_results
            jp sm_menu

; no files: on with the level
sm_nofiles:
            pop af
            or a
            ld a, (menu_level)
            jp z, smn_level
            call results_next
            cp 120
            jp c, smn_level
            xor a
smn_level:
            ld (pv_level), a
            call sm_restore
            ld a, (pv_level)
            scf
            ret

; the level's screen back (the colours are black)
sm_restore:
            call cls
            nextreg $70, $10
            nextreg $15, $03
            jp copper_init

; the screen's colours faded in, then what's held let go before anything counts
scr_show:
            ld hl, scr_fade
            call fade_in
            ld a, $FF
            ld (ui_prev), a
            ld hl, kb_prev
            ld b, 8
ss_held:
            ld (hl), a
            inc hl
            djnz ss_held
            ret

; and out
scr_hide:
            ld hl, scr_fade
            jp fade_out

; the screen's colours: MENU.BIN's
scr_pal_menu:
            ld hl, MN_PAL6
            ld de, scr_pal
            ld bc, 48
            ldir
            ret

; MENUBG.BIN into Layer 2: carry if it can't be read
scr_bg:
            ld ix, menubg_name
            ld a, L2_PAGE
            ld b, 10
            jp load_file

; ------------------------------------------------------------------ the menu (4401h)

sm_menu:
            call snd_stop
            ld ix, title_name
            ld a, L2_PAGE
            ld b, 10
            call load_file
            jp c, smm_none
            ld ix, titlex_name
            ld a, TX_PAGE
            ld b, 3
            call load_file
            jp nc, smm_files
smm_none:
            ld a, (menu_level)      ; (no menu: the level)
            jp sm_play_level
smm_files:
            ld a, TX_PAGE           ; TITLEX.BIN's header, the eyes' counts
            nextreg $57, a
            ld hl, WINDOW
            ld de, tx_hdr
            ld bc, 256
            ldir
            ld hl, tx_hdr + 128
            ld de, eye_ct
            ld bc, 40
            ldir
            ld a, (tx_hdr + 8 + 8 * G_REEL + 2) ; the scroller's lines
            ld (sc_l0), a
            ld (lc_line), a
            ld a, (tx_hdr + 8 + 8 * G_REEL + 4)
            ld (sc_n), a
            ld a, G_REEL            ; its tile
            ld c, 0
            call tx_src
            ld de, reel_buf
            ld bc, 96
            ldir
            nextreg $50, MENU_PAGE
            ld hl, reel_buf         ; the scroller's tile all along it (7CBCh)
            ld de, sc_hide
            ld bc, 96
            ldir
            ld de, 24
            ld b, 35
smm_reel:
            push bc
            push de
            ld hl, reel_buf
            ld b, 8
            ld a, (sc_n)
            ld c, a
            call l2_cols
            pop de
            ld hl, 8
            add hl, de
            ex de, hl
            pop bc
            djnz smm_reel
            ld a, 4
            ld (sc_pos), a
            xor a
            ld (sc_wait), a
            ld a, T_SCROLL
            call piece
            ld (sc_ptr), hl
            ld (sc_start), hl
            call sc_ends
            call menu_rating
            call menu_icon
            call scr_pal_menu
            call scr_show
smm_loop:
            call wait_frame
            call scroller
            call eyes
            call ui_read
            ld a, (ui_key)
            cp $1B
            jp z, smm_exit
            cp '1'
            jp z, smm_play
            cp 13
            jp z, smm_play
            cp '2'
            jp z, smm_code
            cp '3'
            jp z, smm_sound
            cp '4'
            jp z, smm_input
            ld a, (ui_hit)
            and U_GO | U_MOUSE
            jp nz, smm_play
            ld a, (keys_hit)
            and K_UP
            jp nz, smm_up
            ld a, (keys_hit)
            and K_DOWN
            jp nz, smm_down
            jp smm_loop
smm_up:
            ld a, (menu_level)      ; the next rating, from its first level
            call rating_of
            cp 3
            jp nc, smm_loop
            inc a
            jp smm_rate
smm_down:
            ld a, (menu_level)
            call rating_of
            or a
            jp z, smm_loop
            dec a
smm_rate:
            ld e, a
            ld d, 30
            mul d, e
            ld a, e
            ld (menu_level), a
            call menu_rating
            jp smm_loop
smm_sound:                          ; on, effects only, off (44B3h)
            ld a, (drv_ok)
            or a
            ld b, 2
            jp z, sms_n
            inc b
sms_n:
            ld a, (snd_idx)
            inc a
            cp b
            jp c, sms_set
            xor a
sms_set:
            ld (snd_idx), a
            ld e, a
            ld d, 0
            ld hl, snd_opts
            add hl, de
            ld a, (hl)
            ld (snd_opt), a
            call menu_icon
            jp smm_loop
smm_play:
            call scr_hide
            xor a                   ; (the tunes from the first again: [1F6Dh])
            ld (tune_next), a
            ld a, (menu_level)
            jp sm_preview
smm_code:
            call scr_hide
            jp sm_code
smm_input:
            call scr_hide
            jp sm_input
smm_exit:                           ; (Break: the PC's Esc, to DOS; here the Next starts again)
            call scr_hide
            nextreg $02, $01
smm_stop:
            jp smm_stop

snd_opts:   db 0, 1, 3              ; ([25A7h] for each: off, effects, music and effects)

; A = the rating of level A
rating_of:
            ld b, -1
ro_30:
            inc b
            sub 30
            jp nc, ro_30
            ld a, b
            ret

; the rating's sign (4EA2h), the sound's icon (4E37h)
menu_rating:
            ld a, (menu_level)
            call rating_of
            ld c, a
            ld a, G_RATING
            jp tx_blit
menu_icon:
            ld a, (snd_idx)
            ld c, a
            ld a, G_ICON
            jp tx_blit

; the eyes: each counts down a frame at a time, and blinks through its 8
; pictures (2 frames each) once it's below 0 (4F96h)
eyes:
            ld ix, eye_ct
            ld c, 0
ey_one:
            push bc
            ld a, c                 ; (a group without frames: not there)
            add a, a
            add a, a
            add a, a
            add a, 8 + 5
            ld e, a
            ld d, 0
            ld hl, tx_hdr
            add hl, de
            ld a, (hl)
            or a
            jp z, ey_next
            ld l, (ix + 0)
            ld h, (ix + 1)
            dec hl
            ld (ix + 0), l
            ld (ix + 1), h
            ld de, -17
            or a
            sbc hl, de
            jp nz, ey_neg
            ld a, (ix + 2)
            ld (ix + 0), a
            ld a, (ix + 3)
            ld (ix + 1), a
            jp ey_next
ey_neg:
            ld a, (ix + 1)
            or a
            jp p, ey_next
            ld a, (ix + 0)          ; the picture: (-count - 1) / 2
            cpl
            srl a
            pop bc
            push bc
            ld b, a
            ld a, c
            ld c, b
            push ix
            call tx_blit
            pop ix
ey_next:
            ld de, 4
            add ix, de
            pop bc
            inc c
            ld a, c
            cp 10
            jp c, ey_one
            ret

; the scroller (7D0Dh): its words come in at the right 4 pixels a frame,
; a letter each 16, on the scroller's own tile; FFh stops it 100 frames,
; and a CR starts the words again. The 16 pixels at its right are under the
; right end, so they're kept here (sc_hide) and come out from under it.
scroller:
            ld a, (sc_wait)
            or a
            jp z, sr_go
            dec a
            ld (sc_wait), a
            ret
sr_go:
            ld a, (sc_pos)
            add a, 4
            ld (sc_pos), a
            and 15
            jp nz, sr_shift
            ld hl, reel_buf
            ld de, sc_hide
            ld bc, 96
            ldir
            ld hl, (sc_ptr)
            ld a, (hl)
            inc hl
            cp $FF
            jp nz, sr_cr
            ld a, 100
            ld (sc_wait), a
            ld a, (hl)
            inc hl
            jp sr_char
sr_cr:
            cp 13
            jp nz, sr_char
            ld hl, (sc_start)
            ld a, (hl)
            inc hl
sr_char:
            ld (sc_ptr), hl
            call sc_glyph
sr_shift:
            call sc_shift
; the ends, as the scroller's place (7E2Fh)
sc_ends:
            ld a, (sc_pos)
            rrca
            rrca
            and 15
            ld c, a
            push bc
            ld a, G_LEND
            call tx_blit
            pop bc
            ld a, G_REND
            jp tx_blit

; letter A onto sc_hide: its colours 4-7 over the tile, 1-3 or'd into it (7DB7h)
sc_glyph:
            sub '!'
            cp 94
            ret nc
            ld e, a
            ld d, 96
            mul d, e
            ld hl, MN_FONT
            add hl, de
            ld de, sc_hide
            ld b, 96
sg_byte:
            push bc
            ld c, (hl)
            ld a, (de)
            or c
            bit 6, c
            jr z, sg_lo
            and $0F
            ld b, a
            ld a, c
            and $F0
            or b
sg_lo:
            bit 2, c
            jr z, sg_put
            and $F0
            ld b, a
            ld a, c
            and $0F
            or b
sg_put:
            ld (de), a
            inc hl
            inc de
            pop bc
            djnz sg_byte
            ret

; the scroller's columns 24-295 two to the left (4 pixels), the last two
; from sc_hide; through slots 0-1 a page and the next at a time
sc_shift:
            ld a, L2_PAGE
            ld c, 24
            ld b, 8
            call ss_page
            ld a, L2_PAGE + 1
ssh_page:
            push af
            ld c, 0
            ld b, 32
            call ss_page
            pop af
            inc a
            cp L2_PAGE + 9
            jp c, ssh_page
            ld c, 0
            ld b, 6
            call ss_page
            nextreg $50, MENU_PAGE
            nextreg $51, MENU_PAGE + 1
            ld a, (sc_l0)
            ld (lc_line), a
            ld hl, sc_hide
            ld de, 294
            ld b, 2
            ld a, (sc_n)
            ld c, a
            call l2_cols
            ld hl, sc_hide + 24
            ld de, sc_hide
            ld bc, 72
            ldir
            ld b, 24
            xor a
ssh_zero:
            ld (de), a
            inc de
            djnz ssh_zero
            ret

; page A's columns C to C + B - 1 from 2 on (A and A + 1 in slots 0-1)
ss_page:
            nextreg $50, a
            inc a
            nextreg $51, a
            ld d, c
            ld a, (sc_l0)
            ld e, a
ssp_col:
            ld h, d
            inc h
            inc h
            ld l, e
            push bc
            push de
            ld a, (sc_n)
            ld c, a
            ld b, 0
            ldir                    ; (which can end in the next column: the lines go to the last)
            pop de
            pop bc
            inc d
            djnz ssp_col
            ret

; ------------------------------------------------------------------ TITLEX.BIN's pictures

; HL = frame C of group A (in slot 0), IX = the group's entry
tx_src:
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, tx_hdr + 8
            add hl, de
            push hl
            pop ix
            ld d, (ix + 3)          ; a frame's bytes
            ld e, (ix + 4)
            mul d, e
            ld l, (ix + 6)
            ld h, (ix + 7)
            ld a, c
            or a
            jp z, txs_at
            ld b, a
txs_frame:
            add hl, de              ; the next, or the next page's start if it'd cross into it
            push hl
            ld a, h
            and $1F
            ld h, a
            add hl, de
            dec hl
            ld a, h
            pop hl
            cp $20
            jp c, txs_in
            ld a, h
            and $E0
            add a, $20
            ld h, a
            ld l, 0
txs_in:
            djnz txs_frame
txs_at:
            ld a, h
            rlca
            rlca
            rlca
            and 7
            add a, TX_PAGE
            nextreg $50, a
            ld a, h
            and $1F
            ld h, a
            ret

; frame C of group A onto the screen
tx_blit:
            call tx_src
            ld a, (ix + 2)
            ld (lc_line), a
            ld e, (ix + 0)
            ld d, (ix + 1)
            ld b, (ix + 3)
            ld c, (ix + 4)
            call l2_cols
            nextreg $50, MENU_PAGE
            ret

; ------------------------------------------------------------------ Layer 2 at 640 x 256 x 4

; B columns of C bytes from HL to Layer 2's columns from DE, line lc_line
; (2 pixels a byte, the left one on top; 256 bytes a column, 32 a page)
l2_cols:
            ld (lc_col), de
lcc_col:
            push bc
            push hl
            ld hl, (lc_col)
            call l2_addr
            inc hl
            ld (lc_col), hl
            pop hl
            ld b, 0
            ldir
            pop bc
            djnz lcc_col
            ret

; column HL's page in slot 7, DE = its line lc_line there
l2_addr:
            push hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld a, h
            add a, L2_PAGE
            nextreg $57, a
            pop hl
            ld a, l
            and 31
            add a, WINDOW >> 8
            ld d, a
            ld a, (lc_line)
            ld e, a
            ret

; ------------------------------------------------------------------ the keys

; ui_hit: U_GO, U_BACK, U_MOUSE gone down since the last frame; ui_key: a
; key gone down (its letter, 13 Enter, 7Fh Delete, 1Bh Break; 0 none)
ui_read:
            call read_keys
            call read_mouse
            call get_key
            ld c, 0
            ld a, (sk_rows + 7)     ; Space (no Caps), M
            ld b, a
            ld a, (sk_caps)
            or a
            ld a, b
            jp z, ur_sp
            and $FE
ur_sp:
            and $05
            jp z, ur_ent
            set 0, c
ur_ent:
            ld a, (sk_rows + 6)     ; Enter
            and 1
            jp z, ur_brk
            set 1, c
ur_brk:
            ld a, (ui_key)
            cp $1B
            jp nz, ur_joy
            set 1, c
ur_joy:
            push bc
            call joy_read
            pop bc
            ld b, a
            and $50                 ; fire (and A)
            jp z, ur_j2
            set 0, c
ur_j2:
            ld a, b
            and $20                 ; fire 2
            jp z, ur_ms
            set 1, c
ur_ms:
            ld a, (mouse_btn)       ; bit 0 left, 1 right
            ld b, a
            or a
            jp z, ur_ms2
            set 2, c
ur_ms2:
            ld a, b
            and 1
            jp z, ur_mr
            set 0, c
ur_mr:
            ld a, b
            and 2
            jp z, ur_hit
            set 1, c
ur_hit:
            ld a, (ui_prev)
            cpl
            and c
            ld (ui_hit), a
            ld a, c
            ld (ui_prev), a
            ret

; ui_key: the first key gone down since the last call (as above)
get_key:
            ld hl, sk_rows
            ld de, kb_prev
            ld ix, key_ascii
            ld c, 0
            ld b, 8
gk_row:
            ld a, (de)
            cpl
            and (hl)
            and $1F
            push af
            ld a, (hl)
            ld (de), a
            pop af
            jp z, gk_next
            inc c
            dec c
            jp nz, gk_next
            push ix
gk_bit:
            rrca
            jp c, gk_found
            inc ix
            jp gk_bit
gk_found:
            ld c, (ix + 0)
            pop ix
gk_next:
            inc hl
            inc de
            push de
            ld de, 5
            add ix, de
            pop de
            djnz gk_row
            ld a, (sk_caps)         ; Caps: 0 Delete, Space Break, 5-8 the cursor (none)
            or a
            ld a, c
            jp z, gk_set
            cp '0'
            jp nz, gk_c1
            ld a, $7F
            jp gk_set
gk_c1:
            cp ' '
            jp nz, gk_c2
            ld a, $1B
            jp gk_set
gk_c2:
            cp '5'
            jp c, gk_set
            cp '9'
            jp nc, gk_set
            xor a
gk_set:
            ld (ui_key), a
            ret

key_ascii:  db 0, "ZXCV"            ; the half-rows FEh to 7Fh, bits 0-4
            db "ASDFG"
            db "QWERT"
            db "12345"
            db "09876"
            db "POIUY"
            db 13, "LKJH"
            db " ", 0, "MNB"

; ------------------------------------------------------------------ the access code (4967h)

sm_code:
            call scr_bg
            jp c, sm_menu
            ld a, F_ENTER           ; 10 dots
            call piece
            ld (cd_field), hl
            ld b, 10
scd_dots:
            ld (hl), '.'
            inc hl
            djnz scd_dots
            ld a, T_ENTER
            call text_n
            call scr_pal_menu
            call scr_show
            ld hl, (cd_field)       ; the cursor on the first (4C7Eh)
            ld (cd_at), hl
            ld a, '.'
            ld (cd_under), a
            ld a, 20
            ld (cd_blink), a
scd_loop:
            call wait_frame
            ld hl, cd_blink         ; the cursor's cell: its letter or _ in turn, 20 frames each
            dec (hl)
            jp nz, scd_key
            ld (hl), 20
            ld hl, (cd_at)
            ld a, (cd_under)
            cp (hl)
            jp z, scd_bar
            ld (hl), a
            jp scd_draw
scd_bar:
            ld (hl), '_'
scd_draw:
            call cd_show
scd_key:
            call ui_read
            ld a, (ui_key)
            or a
            jp z, scd_loop
            cp $1B                  ; (Break: back to the menu)
            jp z, scd_menu
            cp $7F
            jp z, scd_del
            cp 13
            jp z, scd_done
            cp 'A'
            jp c, scd_loop
            cp 'Z' + 1
            jp nc, scd_loop
            ld hl, (cd_at)          ; a letter, and the cursor on (not past the last)
            ld (hl), a
            inc hl
            ld de, (cd_field)
            ex de, hl
            ld bc, 10
            add hl, bc
            or a
            sbc hl, de
            ex de, hl
            jp nz, scd_on
            dec hl
scd_on:
            ld (cd_at), hl
            ld a, (hl)
            ld (cd_under), a
            call cd_show
            jp scd_loop
scd_del:
            ld hl, (cd_at)          ; this one a dot, and the cursor back
            ld (hl), '.'
            ld a, '.'
            ld (cd_under), a
            ld de, (cd_field)
            or a
            push hl
            sbc hl, de
            pop hl
            jp z, scd_dshow
            dec hl
            ld (cd_at), hl
            ld a, (hl)
            ld (cd_under), a
scd_dshow:
            call cd_show
            jp scd_loop
scd_done:
            ld hl, (cd_at)
            ld a, (cd_under)
            ld (hl), a
            call cd_show
            call code_check
            jp c, scd_bad
            ld a, (menu_level)      ; Code for Level n, Rating ...
            ld b, -1
scd_30:
            inc b
            sub 30
            jp nc, scd_30
            add a, 31
            push bc
            push af
            ld a, F_CLEVEL
            call piece
            pop af
            call fmt_num
            pop bc
            ld a, b
            ld de, F_CRATING
            call rating_name
            ld a, T_CODEOK
            call text_n
            ld b, 120               ; 120 frames, or a button
scd_wait:
            push bc
            call wait_frame
            call ui_read
            pop bc
            ld a, (ui_hit)
            or a
            jp nz, scd_menu
            ld a, (ui_key)
            or a
            jp nz, scd_menu
            djnz scd_wait
            jp scd_menu
scd_bad:
            ld a, T_BADCODE
            call text_n
            ld b, 60
scd_bwait:
            push bc
            call wait_frame
            pop bc
            djnz scd_bwait
scd_menu:
            call scr_hide
            jp sm_menu

; the code's field again
cd_show:
            ld hl, (cd_field)
            dec hl
            dec hl
            dec hl
            jp draw_text

; the rating's name (6 letters) for rating A into text place DE (a piece's number)
rating_name:
            push af
            ld a, e
            call piece
            push hl
            ld a, T_RNAMES
            call piece
            pop de
            pop af
            ld c, a
            add a, a
            add a, c
            add a, a
            ld c, a
            ld b, 0
            add hl, bc
            ld bc, 6
            ldir
            ret

; the code entered: carry if it's not a level's (51A2h); else menu_level, and
; the code's byte as the game takes it from a code (BILLANDTED: the cheat,
; which the game takes and checks the code as any other)
code_check:
            ld hl, (cd_field)
            ld de, cheat_code
            ld b, 10
cc_cheat:
            ld a, (de)
            cp (hl)
            jp nz, cc_sum
            inc hl
            inc de
            djnz cc_cheat
            ld a, $FF
            ld (cheat), a
cc_sum:
            ld hl, (cd_field)       ; the code's copy
            ld de, cd_copy
            ld bc, 10
            ldir
            ld hl, cd_copy          ; letter 10 - (the 9 before's sum & 15) = the game's
            xor a
            ld b, 9
cc_add:
            add a, (hl)
            inc hl
            djnz cc_add
            and $0F
            ld c, a
            ld a, (hl)
            sub c
            ld hl, MN_CODE + 9
            cp (hl)
            scf
            ret nz
            ld a, (cd_copy + 8)     ; the level: letters 8 and 9 less the game's, 4 bits each
            ld hl, MN_CODE + 8
            sub (hl)
            and $0F
            add a, a
            add a, a
            add a, a
            add a, a
            ld c, a
            ld a, (cd_copy + 7)
            ld hl, MN_CODE + 7
            sub (hl)
            and $0F
            or c
            ld (cd_level), a
            and 7                   ; the first 7 turned left 8 - (level & 7) times
            neg
            add a, 8
            ld c, a
cc_turn:
            ld hl, cd_copy + 1
            ld de, cd_copy
            ld a, (de)
            push bc
            ld bc, 6
            ldir
            pop bc
            ld (de), a
            dec c
            jp nz, cc_turn
            ld hl, cd_copy          ; their bits must be the level's
            ld a, (hl)
            rrca
            rrca
            rrca
            and $01
            ld c, a
            inc hl
            ld a, (hl)
            rrca
            and $02
            or c
            ld c, a
            inc hl
            ld a, (hl)
            and $04
            or c
            ld c, a
            inc hl
            ld a, (hl)
            rlca
            rlca
            rlca
            and $08
            or c
            ld c, a
            inc hl
            ld a, (hl)
            rlca
            rlca
            rlca
            and $10
            or c
            ld c, a
            inc hl
            ld a, (hl)
            rrca
            rrca
            rrca
            and $20
            or c
            ld c, a
            inc hl
            ld a, (hl)
            rlca
            rlca
            rlca
            rlca
            and $C0
            or c
            ld hl, cd_level
            cp (hl)
            scf
            ret nz
            cp 120                  ; (none past the last level)
            ccf
            ret c
            ld (menu_level), a
            ld hl, cd_copy          ; the code's byte from it (5260h)
            ld a, (hl)
            rrca
            and $01
            ld c, a
            inc hl
            inc hl
            ld a, (hl)
            add a, a
            and $02
            or c
            ld c, a
            inc hl
            inc hl
            ld a, (hl)
            add a, a
            add a, a
            and $04
            or c
            ld c, a
            inc hl
            ld a, (hl)
            add a, a
            add a, a
            and $08
            or c
            ld (code_byte), a
            or a
            ret

cheat_code: db "BILLANDTED"

; ------------------------------------------------------------------ the input type (4A01h)

sm_input:
            call scr_bg
            jp c, sm_menu
            ld a, T_INPUT
            call text_n
            ld a, (mouse_on)
            or a
            jp z, sin_show
            ld a, T_MOUSE
            call text_n
sin_show:
            call scr_pal_menu
            call scr_show
sin_loop:
            call wait_frame
            call ui_read
            ld a, (ui_key)
            cp $1B
            jp z, sin_menu
            sub '1'
            jp c, sin_loop
            cp 3
            jp nc, sin_loop
            or a
            jp nz, sin_set
            ld b, a
            ld a, (mouse_on)        ; (a mouse only once it has moved)
            or a
            ld a, b
            jp z, sin_loop
sin_set:
            ld (in_type), a
            ld a, 1
            ld (in_set), a
sin_menu:
            call scr_hide
            jp sm_menu

; ------------------------------------------------------------------ the level's preview (4566h)

; level A: its numbers and its picture, then on to play it or back to the menu
sm_preview:
            ld (pv_level), a
            call ov_level_load
            jp c, spv_none
            ld ix, prevbg_name
            ld a, L2_PAGE
            ld b, 10
            call load_file
            jp c, sm_play
            ld a, MAP_PAGE          ; the picture's lines, and its colours 8-15
            nextreg $57, a
            ld a, (WINDOW + $C8)
            ld (lc_line), a
            ld a, (WINDOW + $C9)
            ld (pv_lines), a
            ld hl, MN_PAL6
            ld de, scr_pal
            ld bc, 24
            ldir
            ld hl, WINDOW + $B0
            ld bc, 24
            ldir
            ld a, MAP_PAGE + 3      ; the picture: 208 columns at 120 (7EB2h)
            nextreg $50, a
            ld hl, $0400
            ld de, 60
            ld b, 208
            ld a, (pv_lines)
            ld c, a
            call l2_cols
            nextreg $50, MENU_PAGE
            ld a, F_PNUM            ; the number in its rating
            call piece
            ld a, (rating_n)
            call fmt_num2
            ld a, F_PLEMS
            call piece
            ld a, (total)
            call fmt_num
            ld a, (to_save)         ; the % to be saved ([0041])
            call percent
            push af
            ld a, F_PSAVE
            call piece
            pop af
            call fmt_pct
            ld a, F_PRATE
            call piece
            ld a, (rel_rate)
            call fmt_num2
            ld a, F_PTIME           ; the minutes, and "s" but for 1
            call piece
            ld a, (clock + 1)
            add a, '0'
            ld (hl), a
            ld b, 's'
            cp '1'
            jp nz, spv_s
            ld b, ' '
spv_s:
            ld a, F_PS
            call piece
            ld (hl), b
            ld a, F_PTITLE
            call piece
            ex de, hl
            ld hl, title
            ld bc, 32
            ldir
            ld a, (rating)
            ld de, F_PRATING
            call rating_name
            ld a, T_PREVIEW
            call text_n
            ld a, (in_type)
            add a, T_CONT
            call text_n
            call scr_show
spv_loop:
            call wait_frame
            call ui_read
            ld a, (ui_hit)
            and U_GO | U_MOUSE
            jp nz, spv_play
            ld a, (ui_hit)
            and U_BACK
            jp z, spv_loop
            call scr_hide
            jp sm_menu
spv_play:
            call scr_hide
            jp sm_play
spv_none:
            ld a, (pv_level)
            jp sm_play_level
sm_play:
            call sm_restore
            ld a, (pv_level)
            or a
            ret

; level A, to be loaded (the screens couldn't be shown)
sm_play_level:
            ld (pv_level), a
            call sm_restore
            ld a, (pv_level)
            scf
            ret

; A at HL in 2 places, from the left (4BBEh)
fmt_num2:
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            dec hl
            ld c, 0
            ld b, 10
            call fn_dig
            add a, '0'
            ld (hl), a
            inc hl
            ret

; ------------------------------------------------------------------ the results (46EBh)

sm_results:
            call results_next
            ld (res_next), a
            call scr_bg
            jp c, smr_none
            ld hl, (clock)          ; time up, or all of them accounted for
            ld a, h
            or l
            ld a, T_TIMEUP
            jp z, rs_head
            inc a
rs_head:
            call text_n
            ld a, F_RESCUED
            call piece
            ld a, (res_pct)
            call fmt_pct
            ld a, F_NEEDED
            call piece
            ld a, (res_need)
            call fmt_pct
            ld a, T_RESCUED
            call text_n
            ld a, (tune_next)
            or a
            jp z, rs_failed
            ld a, (res_next)
            cp 120
            jp nc, congrats
            ld a, F_LEVEL           ; the next level's number in its rating, and its code
            call piece
            ld a, (res_next)
rs_30:
            sub 30
            jp nc, rs_30
            add a, 31
            call fmt_num
            call access_code
            ld a, T_CODE
            call text_n
            ld a, T_NEXT
            jp rs_rating
rs_failed:
            ld a, T_RETRY
rs_rating:
            ld hl, in_type
            add a, (hl)
            push af
            call rating_n9
            add a, T_RATING
            call text_n
            pop af
            call text_n
            ld a, (in_type)
            add a, T_MENU
            call text_n
            call scr_pal_menu
            call scr_show
rs_wait:                            ; on to the next level (or this again), or the menu (47A9h)
            call wait_frame
            call ui_read
            ld a, (ui_hit)
            and U_GO
            jp nz, rs_go
            ld a, (ui_hit)
            and U_BACK
            jp z, rs_wait
            call rs_level
            call scr_hide
            jp sm_menu
rs_go:
            call rs_level
            call scr_hide
            ld a, (menu_level)
            jp sm_preview
smr_none:
            call rs_level
            jp sm_play_level

; the level to play next, for the menu too (after the last, the first)
rs_level:
            ld a, (res_next)
            cp 120
            jp c, rsl_set
            xor a
rsl_set:
            ld (menu_level), a
            ret

; after the last level: the congratulations, then the menu (47E0h)
congrats:
            call scr_bg             ; (the results' words off)
            jp c, smr_none
            ld a, T_CONGRATS
            call text_n
            ld a, (in_type)
            add a, T_CONT
            call text_n
            call scr_pal_menu
            call scr_show
cg_wait:
            call wait_frame
            call ui_read
            ld a, (ui_hit)
            and U_GO | U_BACK
            jp z, cg_wait
            call rs_level
            call scr_hide
            jp sm_menu

; the level that's over: IN % and the % needed, passed or not (the next
; tune if it was), and A = the level to play next (the same if not passed)
results_next:
            ld a, (saved)           ; ([0040], [0041])
            call percent
            ld (res_pct), a
            ld a, (to_save)
            call percent
            ld (res_need), a
            ld hl, res_need         ; passed: IN % at least the % needed
            ld a, (res_pct)
            cp (hl)
            sbc a, a
            cpl
            ld (tune_next), a       ; (FFh: the next tune)
            and 1
            ld hl, level
            add a, (hl)
            ret

; HL = piece A of the text
piece:
            add a, a
            ld l, a
            ld h, 0
            ld de, MN_TEXT
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ret

; ------------------------------------------------------------------ the numbers

; A as a percentage at HL: the number, then %, in 4 places (4B5Ch)
fmt_pct:
            push hl
            inc hl
            inc hl
            inc hl
            ld (hl), ' '
            pop hl
            call fmt_num
            ld (hl), '%'
            ret

; A at HL, from the left of 3 places blanked first; HL after it (4B68h)
fmt_num:
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            dec hl
            dec hl
            ld c, 0                 ; (a digit written yet)
            ld b, 100
            call fn_dig
            ld b, 10
            call fn_dig
            add a, '0'
            ld (hl), a
            inc hl
            ret
fn_dig:
            ld e, '0' - 1
fnd_1:
            inc e
            sub b
            jp nc, fnd_1
            add a, b
            ld d, a
            ld a, e
            cp '0'
            jp nz, fnd_put
            inc c
            dec c
            jp z, fnd_skip
fnd_put:
            ld (hl), a
            inc hl
            ld c, 1
fnd_skip:
            ld a, d
            ret

; the game's word on it, 0-8 (rating_message 48F6h): IN %, against the % needed
rating_n9:
            ld a, (res_need)
            ld c, a
            ld a, (res_pct)
            ld b, a
            cp 100
            ld a, 8                 ; superb
            ret z
            ld a, b
            or a
            ret z                   ; rock bottom
            ld a, c
            srl a
            ld e, a
            ld a, b
            cp e
            ld a, 1                 ; rethink
            ret c
            ld a, b
            add a, 5
            cp c
            ld a, 2                 ; more practice
            ret c
            ld a, b
            inc a
            cp c
            ld a, 3                 ; pretty close
            ret c
            ld a, 4                 ; so near
            ret z
            ld a, b
            cp c
            ld a, 5                 ; right on
            ret z
            ld a, c
            add a, 20
            ld e, a
            ld a, b
            cp e
            ld a, 6                 ; no problem
            ret c
            inc a                   ; stormed
            ret

; the access code for level res_next with IN % res_pct (5042h), into the text:
; its 10 letters from the game's with the bits of the level, the % and the
; code's byte or'd in by code_bits, the level added to 2 more and a checksum
; to the last, and the first 7 turned round
access_code:
            ld a, F_CODE
            call piece
            push hl
            ex de, hl
            ld hl, MN_CODE
            ld bc, 10
            ldir
            pop ix
            ld a, (code_byte)
            ld (ac_src + 1), a
            ld a, (res_next)
            ld (ac_src), a
            ld a, (res_pct)
            ld (ac_src + 2), a
            ld hl, code_bits
            push ix
            pop de
ac_entry:
            ld a, (hl)              ; the letter's index (FFh: the end)
            inc a
            jp z, ac_add
            dec a
            push hl
            ld l, a
            ld h, 0
            add hl, de
            ex (sp), hl
            inc hl
            ld a, (hl)              ; the source
            inc hl
            push de
            ld e, a
            ld d, 0
            push hl
            ld hl, ac_src
            add hl, de
            ld a, (hl)
            pop hl
            and (hl)                ; the mask
            inc hl
            ld b, (hl)              ; the shift: +left, -right
            inc hl
            inc b
            dec b
            jp z, ac_or
            jp m, ac_right
ac_left:
            add a, a
            djnz ac_left
            jp ac_or
ac_right:
            srl a
            inc b
            jp nz, ac_right
ac_or:
            pop de
            ex (sp), hl
            or (hl)
            ld (hl), a
            pop hl
            jp ac_entry
ac_add:
            ld a, (res_next)        ; letters 8 and 9: + the level's low and high 4 bits
            ld b, a
            and $0F
            add a, (ix + 7)
            ld (ix + 7), a
            ld a, b
            rrca
            rrca
            rrca
            rrca
            and $0F
            add a, (ix + 8)
            ld (ix + 8), a
            push ix                 ; letter 10: + the sum of the 9 before's low 4 bits
            pop hl
            xor a
            ld b, 9
ac_sum:
            add a, (hl)
            inc hl
            djnz ac_sum
            and $0F
            add a, (hl)
            ld (hl), a
            ld a, (res_next)        ; the first 7 turned right 8 - (level & 7) times
            and 7
            neg
            add a, 8
            ld c, a
ac_turn:
            push ix
            pop hl
            ld de, 6
            add hl, de
            ld b, (hl)              ; (the last goes first)
            ld d, h
            ld e, l
            dec hl                  ; DE = the 7th, HL = the 6th
            push bc
            ld bc, 6
            lddr
            pop bc
            ld (ix + 0), b
            dec c
            jp nz, ac_turn
            ret

; the bits the code takes: the letter, the source (0 the level, 1 the code's
; byte, 2 the %), the mask, the shift (+ left, - right)
code_bits:
            db 0, 0, $01, 3,   0, 1, $01, 1,   0, 2, $01, 2
            db 1, 0, $02, 1,   1, 2, $02, -1
            db 2, 0, $04, 0,   2, 1, $02, -1,  2, 2, $04, -1
            db 3, 0, $08, -3,  3, 2, $08, -2
            db 4, 0, $10, -3,  4, 1, $04, -2,  4, 2, $10, -1
            db 5, 0, $20, -5,  5, 1, $08, -2,  5, 2, $20, -3
            db 6, 0, $C0, -4,  6, 2, $40, -6
            db $FF

; ------------------------------------------------------------------ the text

; piece A of the text
text_n:
            call piece
; the text at HL (4D4Dh): its column (1-40, 0 at the end), its row (0-21), a
; byte (0: its colour 0 see-through, else drawn too), then letters to a CR; again
draw_text:
            ld a, (hl)
            or a
            ret z
            dec a
            ld (dt_col), a
            inc hl
            ld e, (hl)
            inc hl
            ld a, (hl)
            ld (dt_op), a
            inc hl
            ld d, 0
            push hl
            ld hl, MN_ROWS
            add hl, de
            ld a, (hl)
            ld (dt_y), a
            pop hl
dt_char:
            ld a, (hl)
            inc hl
            cp 13
            jp z, draw_text
            push hl
            sub '!'
            cp 94
            call c, draw_glyph
            pop hl
            ld a, (dt_col)
            inc a
            ld (dt_col), a
            jp dt_char

; letter A (0 = !) at text column dt_col, line dt_y (8 byte columns a
; letter: 4 letters a page)
draw_glyph:
            ld e, a
            ld d, 96
            mul d, e
            ld hl, MN_FONT
            add hl, de
            ld a, (dt_col)
            ld c, a
            srl a
            srl a
            add a, L2_PAGE
            nextreg $57, a
            ld a, c
            and 3
            add a, a
            add a, a
            add a, a
            add a, WINDOW >> 8
            ld d, a
            ld a, (dt_y)
            ld e, a
            ld c, 8
dg_col:
            push de
            ld b, 12
            ld a, (dt_op)
            or a
            jp z, dg_px
dg_op:
            ld a, (hl)              ; (all of it)
            ld (de), a
            inc hl
            inc e
            djnz dg_op
            jp dg_end
dg_px:
            ld a, (hl)
            or a
            jp z, dg_next
            cp $10
            jp c, dg_right          ; only the right pixel
            and $0F
            jp z, dg_left           ; only the left one
            ld a, (hl)
            ld (de), a
            jp dg_next
dg_right:
            ld a, (de)
            and $F0
            or (hl)
            ld (de), a
            jp dg_next
dg_left:
            ld a, (de)
            and $0F
            or (hl)
            ld (de), a
dg_next:
            inc hl
            inc e
            djnz dg_px
dg_end:
            pop de
            inc d
            dec c
            jp nz, dg_col
            ret

; ------------------------------------------------------------------ the overlay's variables

menu_level: db 0                    ; [1F6Bh] the level the menu plays
pv_level:   db 0
snd_idx:    db 2                    ; [1F71h] the sound option: 0 off, 1 effects, 2 music too
in_type:    db 2                    ; [25A6h] the words for: 0 a mouse, 1 a joystick, 2 the keys
in_set:     db 0                    ; 1: chosen on its screen
code_byte:  db $FF                  ; [491Dh] the access code's byte (FFh: the game's, not read yet)
cheat:      db 0                    ; [1F74h] BILLANDTED
res_next:   db 0                    ; the results: the level to play next
res_pct:    db 0                    ; [0040] IN %
res_need:   db 0                    ; [0041] the % needed
ac_src:     ds 3                    ; the access code's level, byte and %
dt_col:     db 0
dt_y:       db 0
dt_op:      db 0
lc_col:     dw 0
lc_line:    db 0
pv_lines:   db 0
ui_hit:     db 0
ui_prev:    db 0
ui_key:     db 0
kb_prev:    ds 8
cd_field:   dw 0
cd_at:      dw 0
cd_under:   db 0
cd_blink:   db 0
cd_level:   db 0
cd_copy:    ds 10
sc_pos:     db 0                    ; [0021] the scroller
sc_wait:    db 0                    ; [0023]
sc_ptr:     dw 0                    ; [001F]
sc_start:   dw 0                    ; [001D]
sc_l0:      db 0
sc_n:       db 0
scr_fade:   db $10, 0, 16           ; the screen's 16 colours
            dw scr_pal
            db 0
scr_pal:    ds 48
eye_ct:     ds 40                   ; the eyes' counts and what they start again from
reel_buf:   ds 96                   ; the scroller's tile, 8 columns of 12
sc_hide:    ds 96                   ; its last 16 pixels, under the right end
tx_hdr:     ds 256                  ; TITLEX.BIN's header
ov_end:
