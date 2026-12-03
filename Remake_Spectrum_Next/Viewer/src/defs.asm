; Lemmings (1991) - Spectrum Next asset viewer
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis); music by Tony Williams (Sound Images)
;
; defs.asm: the memory map, the ports and the screen's layout.

; ------------------------------------------------------------------ memory (8K pages)

DRV         EQU $4000           ; the Tandy driver's block (slots 2-4, pages 16-18): its offset n is at DRV + n
DRV_PAGE    EQU 16
WINDOW      EQU $E000           ; slot 7: the window onto Layer 2, the level buffer, the files as they load
SRC         EQU $0000           ; slots 0-1: an item bank's pixels being read (two pages in a row)
L2_BANK     EQU 10              ; Layer 2, 320x256: banks 10-14, pages 20-29
L2_PAGE     EQU L2_BANK * 2
LEM_PAGE    EQU 30              ; LEMMINGS.BIN (10 pages)
STY_PAGE    EQU 40              ; STYLEn.BIN (up to 21 pages)
LVL_PAGE    EQU 61              ; the level buffer: 1600 columns of 160 bytes, 51 to a page (32 pages)
LVL_COLS    EQU 51
STACK_TOP   EQU $DE00

; ------------------------------------------------------------------ the Next

REG_SELECT  EQU $243B
AY_SELECT   EQU $FFFD           ; AY register select (and the Turbosound chip's)
AY_DATA     EQU $BFFD
LAYER2_PORT EQU $123B
CTC0        EQU $183B
CTC1        EQU $193B           ; counts channel 0's periods
CTC_TC      EQU 64              ; with the 256 prescaler: an interrupt every 16384 clocks
DMA_PORT    EQU $6B
F_OPEN      EQU $9A             ; esxDOS (RST 08h, then the code)
F_CLOSE     EQU $9B
F_READ      EQU $9D

; ------------------------------------------------------------------ the screen (Layer 2, 320x256)

VIEW_TOP    EQU 28              ; the picture's 160 rows (a level is 160 high)
VIEW_H      EQU 160
INFO_TOP    EQU 190             ; the five text lines under it, 8 apart (then the menu at 232, 240)
UI_BG       EQU $F0             ; the viewer's own colours (palette entries F0h-F7h)
UI_TEXT     EQU $F1
UI_HI       EQU $F2
UI_DIM      EQU $F3
UI_RED      EQU $F4
UI_GREEN    EQU $F5
UI_BOX      EQU $F6
UI_BAR      EQU $F7
TRANSP      EQU $FF             ; an item's see-through pixel

; ------------------------------------------------------------------ the keys (bits of keys_held / keys_hit)

K_UP        EQU $0001
K_DOWN      EQU $0002
K_LEFT      EQU $0004
K_RIGHT     EQU $0008
K_ENTER     EQU $0010
K_SPACE     EQU $0020
K_T         EQU $0040
K_O         EQU $0080
K_P         EQU $0100
K_1         EQU $0200           ; 1-6: K_1 << n
K_REPEATS   EQU $000F           ; the cursor keys repeat when held

NUM_LEVELS  EQU 120
NUM_TUNES   EQU 21
NUM_SFX     EQU 18
