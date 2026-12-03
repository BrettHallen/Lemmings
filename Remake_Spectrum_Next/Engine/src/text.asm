; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; text.asm: the viewer's text on Layer 2 (gfx.asm), as it is.

; ------------------------------------------------------------------ text

; The 48K ROM's letters (copied at the start), 6 pixels wide: each letter's
; columns 1-6 (its first and last are empty), so 53 to a line.

; the string at HL (0 at its end) at (tx_x, tx_y) in tx_fg on tx_bg; tx_x moves on; HL at the 0
print_str:
            ld a, (hl)
            or a
            ret z
            inc hl
            push hl
            call print_char
            pop hl
            jp print_str

; the string after the call
pr:
            pop hl
            call print_str
            inc hl
            jp (hl)

; HL as a number
print_num:
            call num_str
            jp print_str

; A as a number
print_a:
            ld l, a
            ld h, 0
            jp print_num

; the letter A
print_char:
            sub 32
            jp nc, pch_1
            xor a
pch_1:
            cp 96
            jp c, pch_2
            xor a
pch_2:
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, font
            add hl, de
            ex de, hl
            ld c, $40
pch_col:
            push de
            push bc
            ld hl, (tx_x)
            call l2_col
            ld a, (tx_y)
            ld l, a
            pop bc
            ld b, 8
pch_row:
            ld a, (de)
            and c
            ld a, (tx_bg)
            jp z, pch_put
            ld a, (tx_fg)
pch_put:
            ld (hl), a
            inc l
            inc de
            djnz pch_row
            ld hl, (tx_x)
            inc hl
            ld (tx_x), hl
            pop de
            srl c
            ld a, c
            cp 1
            jp nz, pch_col
            ret

; the text's place: DE = x, B = y, A = the colour (on the background)
at:
            ld (tx_x), de
            ld (tx_fg), a
            ld a, b
            ld (tx_y), a
            ld a, UI_BG
            ld (tx_bg), a
            ret

; HL = the number as digits (num_buf), no leading zeros
num_str:
            ld de, num_buf
            ld bc, -10000
            call ns_digit
            ld bc, -1000
            call ns_digit
            ld bc, -100
            call ns_digit
            ld bc, -10
            call ns_digit
            ld a, l
            add a, '0'
            ld (de), a
            inc de
            xor a
            ld (de), a
            ld hl, num_buf
            ret
ns_digit:
            ld a, '0' - 1
nd_loop:
            inc a
            add hl, bc
            jp c, nd_loop
            sbc hl, bc
            cp '0'
            jp nz, nd_put
            push hl
            ld hl, num_buf
            or a
            sbc hl, de
            pop hl
            ret z
            ld a, '0'
nd_put:
            ld (de), a
            inc de
            ret

; A (0-255) as three digits at HL
dig3:
            ld b, '0' - 1
d3_h:
            inc b
            sub 100
            jp nc, d3_h
            add a, 100
            ld (hl), b
            inc hl
            ld b, '0' - 1
d3_t:
            inc b
            sub 10
            jp nc, d3_t
            add a, 10 + '0'
            ld (hl), b
            inc hl
            ld (hl), a
            ret

; A = A * 100 / the lemmings, rounded down (the status line's IN %, the menus')
percent:
            ld d, a
            ld e, 100
            mul d, e
            ex de, hl
            ld a, (total)
            or a
            ret z
            ld c, a
            ld b, 0
            ld a, -1
pct_div:
            inc a
            or a
            sbc hl, bc
            jp nc, pct_div
            ret
