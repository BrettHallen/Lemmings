; Lemmings (1991) - Spectrum Next engine
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by DMA Design (Psygnosis)
;
; defs.asm: the memory map, the ports, the screen's layout, the lemming record.

; ------------------------------------------------------------------ memory (8K pages)
;
; Slots (the Z80's 8K windows) while a level plays:
;   0  0000h  TRIG:  the trigger map, the page a lookup needs
;   1  2000h  TERR:  the terrain, the page a lookup needs
;   2-3 4000h SRC:   two pages in a row of an item bank being read
;   4-6 8000h the program (pages 4, 5, 0), the vectors at DF00h, the stack below
;   7  E000h  WINDOW: Layer 2, a file as it loads
; While a file is read (esxDOS) slots 0-3 hold the ROM and bank 5 (and are
; put back after). The menus between the levels (menus.asm) run with their
; own code in slots 2-3 (pages 6-7) and MENU.BIN in slots 0-1.

TRIG        EQU $0000
TERR        EQU $2000
SRC         EQU $4000
WINDOW      EQU $E000
STACK_TOP   EQU $DE00

L2_BANK     EQU 10              ; Layer 2, 320x256: banks 10-14, pages 20-29
L2_PAGE     EQU L2_BANK * 2
PAT_PAGE    EQU 30              ; the lemmings' frames as 4-bit 16x16 sprite patterns (128 bytes each, 6 pages)
PANEL_PAGE  EQU 36              ; the skill panel, 320x40 a column at a time (2 pages)
MAP_PAGE    EQU 40              ; Lnnn.MAP (37 pages): its header, trigger map, terrain
MAP_TRIG    EQU MAP_PAGE + 1
MAP_TERR    EQU MAP_PAGE + 4
STY_PAGE    EQU 77              ; STYLEn.BIN: its first page, then the pages with the objects (up to 12)
SCRATCH     EQU 89              ; a page for anything passing through
EXTRA_PAGE  EQU 90              ; EXTRA.BIN (3 pages)
OV_PAGE     EQU 93              ; the overlay's pixels kept (2 pages)
MM_PAGE     EQU 95              ; the minimap
MENU_PAGE   EQU 38              ; GFX/MENU.BIN, the menus' colours, letters and text (2 pages): slots 0-1 for the menus
OV_PAGE0    EQU 6               ; the overlay, the menus' code (menus.asm, 2 pages): slots 2-3 for the menus
TX_PAGE     EQU MAP_PAGE        ; GFX/TITLEX.BIN while the menu is up (3 pages)
DRV_PAGE    EQU 16              ; MUSIC/DRIVER.BIN, the Tandy driver's block (3 pages): slots 0-2 while it ticks
DRV         EQU $0000           ; (so its offset n is at DRV + n then)
LEM_PAGE    EQU MAP_PAGE        ; LEMMINGS.BIN, read once at the start (10 pages, where the level goes later)
LVL_COLS    EQU 51              ; terrain columns a page (160 bytes each)

; ------------------------------------------------------------------ the Next

REG_SELECT  EQU $243B
LAYER2_PORT EQU $123B
SPR_SLOT    EQU $303B           ; sprite / pattern select
SPR_ATTR    EQU $57
SPR_PAT     EQU $5B
AY_SELECT   EQU $FFFD           ; AY register select (and the Turbosound chip's)
AY_DATA     EQU $BFFD
CTC0        EQU $183B
CTC1        EQU $193B
CTC_TC      EQU 64
F_OPEN      EQU $9A
F_CLOSE     EQU $9B
F_READ      EQU $9D
MOUSE_X     EQU $FBDF           ; Kempston mouse
MOUSE_Y     EQU $FFDF
MOUSE_B     EQU $FADF

; ------------------------------------------------------------------ the screen (Layer 2, 320x256)

VIEW_TOP    EQU 28              ; the level's 160 rows
VIEW_H      EQU 160
PANEL_TOP   EQU VIEW_TOP + VIEW_H   ; the panel's 40 rows
UI_BG       EQU $F0             ; the engine's own colours (palette entries F0h-F7h)
UI_TEXT     EQU $F1
UI_HI       EQU $F2
UI_DIM      EQU $F3
COP_LINE    EQU 32              ; Layer 2's row 0 is the copper's line -32 (the ULA's top is line 0)
COP_H       EQU 40              ; the copper's WAITs: past the right border (in 8-pixel steps)

; ------------------------------------------------------------------ the keys (bits of keys_held / keys_hit)

K_UP        EQU $0001
K_DOWN      EQU $0002
K_LEFT      EQU $0004
K_RIGHT     EQU $0008
K_FIRE      EQU $0010           ; Space, M, Enter, a joystick's fire
K_FAST      EQU $0020           ; Symbol Shift: the cursor moves faster
K_NEXT      EQU $0040           ; N: the next level (for now)
K_BACK      EQU $0080           ; B: the level before
K_REPEATS   EQU $000F

; ------------------------------------------------------------------ the lemming record (as the original's, DS:0088)

NUM_LEMS    EQU 80
LREC        EQU $2D
L_X         EQU $00             ; x (word)
L_Y         EQU $02             ; y (word): the game's y, the row of the feet + 16
L_OX        EQU $04             ; the frame's offset from (x, y) (words)
L_OY        EQU $06
L_ST        EQU $08             ; the state bits (word)
L_ANIM      EQU $0C             ; the animation's first item in LEMMINGS.BIN (word; the original keeps a pointer)
L_FLT       EQU $0E             ; the floater table index (word)
L_CELLS     EQU $16             ; a blocker's 9 saved trigger cells
L_1F        EQU $1F             ; (8 for a digger)
L_BOMB      EQU $20
L_BRICKS    EQU $21
L_PART      EQU $22
L_FALL      EQU $23
L_FLAGS     EQU $24             ; bit 0 climber, bit 7 shrugging
L_FLOAT     EQU $25
L_GONE      EQU $26             ; FFh: gone
L_DIR       EQU $27             ; +1 right, -1 left
L_FRAME     EQU $28
L_NFR       EQU $29             ; frames each way (the left-facing ones follow)
L_2A        EQU $2A
L_AHEAD     EQU $2B             ; the trigger cell 2 up and 2 ahead
L_UNDER     EQU $2C             ; the trigger cell underfoot

ST_SPLAT    EQU $0001
ST_EXPLODE  EQU $0002
ST_FALL     EQU $0004
ST_JUMP     EQU $0008
ST_DIG      EQU $0010
ST_CLIMB    EQU $0020
ST_HOIST    EQU $0040
ST_BUILD    EQU $0080
ST_BLOCK    EQU $0100
ST_BASH     EQU $0200
ST_FLOAT    EQU $0400
ST_MINE     EQU $0800
ST_DROWN    EQU $1000
ST_EXIT     EQU $2000
ST_FRY      EQU $4000
ST_OHNO     EQU $8000

; the animations' first items in LEMMINGS.BIN (FORMAT.md)
A_WALK      EQU 0               ; walking r, jumping r, walking l, jumping l: 9 frames each way
A_DIG       EQU 18
A_CLIMB     EQU 34
A_DROWN     EQU 50
A_HOIST     EQU 66
A_BUILD     EQU 82
A_BASH      EQU 114
A_MINE      EQU 178
A_FALL      EQU 226
A_FLOAT     EQU 234             ; opening umbrella r, floating r, then l: 8 frames each way
A_SPLAT     EQU 250
A_EXIT      EQU 266
A_FRY       EQU 274
A_BLOCK     EQU 288
A_SHRUG     EQU 304
A_OHNO      EQU 320
A_EXPLODE   EQU 336
NUM_FRAMES  EQU 336             ; the 16-wide frames, as sprite patterns

; an object (32 of them, OBJ bytes each, in obj_tab)
OBJ         EQU 16
O_X         EQU 0               ; x, row (words, signed)
O_Y         EQU 2
O_TYPE      EQU 4               ; 0-15, FFh: none
O_DRAW      EQU 5               ; bit 0 upside down, 1 behind, 2 only on terrain
O_ANIM      EQU 6               ; bit 0 plays once (traps), bit 1 animating
O_FRAME     EQU 7               ; the frame counter
O_NFR       EQU 8               ; its frames
O_SHOW      EQU 9               ; the frame shown
O_W         EQU 10
O_H         EQU 11
O_ITEM      EQU 12              ; its first frame's item (word)
O_SHOWN     EQU 14              ; the frame last drawn (FFh: never)
O_SND       EQU 15              ; the sound a trap makes (0: none)
