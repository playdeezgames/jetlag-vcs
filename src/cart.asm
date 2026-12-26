; JetLag for the VCS: steer a jet between the blocks, 4K and no extra RAM.
;
; The board is 40 columns of one playfield block by 29 rows of 6 lines. A row holds at most one charm, so it has the
; playfield and its colour to itself. The jet and its tail are player 0, moved one column a row with HMOVE. The walls
; are missile 1 and player 1. HMOVE blanks the left edge on the first line of each row, so the right wall skips that
; line too, and both look like bricks.
; Numbers are decimal (BCD), low byte first. tools/build.py adds the tables and the colours.

VSYNC = $00
VBLANK = $01
WSYNC = $02
NUSIZ1 = $05
COLUP0 = $06
COLUP1 = $07
COLUPF = $08
COLUBK = $09
CTRLPF = $0A
PF0 = $0D
PF1 = $0E
PF2 = $0F
RESP0 = $10
AUDC0 = $15
AUDF0 = $17
AUDV0 = $19
GRP0 = $1B
GRP1 = $1C
ENAM1 = $1E
HMP0 = $20
VDELP0 = $25
HMOVE = $2A
HMCLR = $2B
INPT4 = $3C
SWCHA = $280
SWCHB = $282
INTIM = $284
TIM64T = $296

; zero page
board = $80             ; 30 rows: charm << 6 | column (0 none, 1 block, 2 coin, 3 bank); row 0 is behind the score
tail = $9E              ; 6 columns, the jet's head first
dir = $A4               ; 1 right, 255 left
timer = $A5             ; frames until the next step
run = $A6               ; steps since the last turn
kept = $A7              ; what the last crash banked. kept, money and points+1 are also read as one number, see crash
money = $A8
points = $A9            ; 2 bytes, high first: what the next turn scores, 1 + 2 + ... + run
score = $AB             ; 3 bytes
high = $AE              ; 3 bytes
bank = $B1              ; 3 bytes
bombs = $B4
mode = $B5              ; 0 title, 1 playing, 2 just crashed, 3 results
wait = $B6
rng = $B7               ; 4 bytes
clock = $BB
fire = $BC              ; the button last frame
sfx = $BD               ; 2 voices: place in SFX, 0 silent
sfxt = $BF              ; 2 voices: frames left
hue = $C1               ; the head's colour
tall = $C2              ; lines to a row of text
fade = $C3              ; added to the colours after each row of text
hm = $C4                ; 6 bytes: the tail's moves, for HMP0; the last is always 0
card = $C4              ; (cards only) place in CARDS
ch = $CA                ; 10 characters of text
c1 = $D4                ; text colours: cells 0-4, 5-8, 9
c2 = $D5
c3 = $D6
lc = $D7
fn = $D4                ; (while building text) font pointers
fr = $D6
tmp = $D8
tb = $D9                ; text as playfield bits: 6 columns of 5 rows, bottom row first
row = $D9               ; from here to $E5: the board's kernel, once the text has been shown
reg = $DA
v1 = $DB
v2 = $DC
ty = $DD
nreg = $DE
nv1 = $DF
nv2 = $E0
nty = $E1
nc0 = $E2
nhue = $E3
charm = $E4
ncol = $E5
; the stack has $F7 to $FF

.org $F000
boot:
	sei
	cld
	ldx #0
	txa
clear:
	dex
	txs
	pha
	bne clear           ; leaves the stack at $FF
	lda #$A5
	sta rng
	lda #$20            ; missile 1 four wide
	sta NUSIZ1
	lda #1
	sta VDELP0
	lda #WALL
	sta COLUP1
	lda #156
	ldx #1
	jsr place
	lda #1              ; missiles start one clock before players
	ldx #3
	jsr place

; ------------------------------------------------------------------------------------------------ the frame
main:
	lda #2
	sta WSYNC
	sta VBLANK
	sta VSYNC
	sta WSYNC
	sta WSYNC
	sta WSYNC
	lda #0
	sta VSYNC
	lda #43
	sta TIM64T
	inc clock
	jsr controls
	lda mode
	beq vb_wait
	cmp #3
	beq vb_wait
	jsr hud
vb_wait:
	lda INTIM
	bne vb_wait
	sta WSYNC
	sta VBLANK
	lda mode
	beq cards_title
	cmp #3
	beq cards_results
	jmp screen
cards_title:
	lda #TITLE_CARD
	bne cards           ; always
cards_results:
	lda #RESULTS_CARD
cards:
	jmp show_cards

after:                  ; the picture is done
	lda #2
	sta WSYNC
	sta VBLANK
	lda #35
	sta TIM64T
	jsr sounds
	lda mode
	cmp #1
	bne not_playing
	dec timer
	bne os_wait
	lda #6
	sta timer
	jsr step
	jmp os_wait
not_playing:
	jsr random8         ; so that no two runs start alike
	lda mode
	cmp #2
	bne os_wait
	lda clock           ; the wreck flashes, then the results
	and #4
	beq dark
	lda #HEAD_FLASH
	bne lit             ; always
dark:
	lda #HEAD
lit:
	sta hue
	dec wait
	bne os_wait
	lda #3
	sta mode
os_wait:
	lda INTIM
	bne os_wait
	jmp main

; X: 0 player 0, 1 player 1, 3 missile 1. A: 0 to 159. Two lines.
place:
	sta HMCLR
	clc
	adc #33
	sta WSYNC
	sec
	nop
place15:
	sbc #15
	bcs place15
	sta RESP0,x
	eor #7
	asl
	asl
	asl
	asl
	sta HMP0,x
	sta WSYNC
	sta HMOVE
	ldx #6
settle:
	dex
	bne settle
	sta HMCLR
	rts

; ------------------------------------------------------------------------------------------------ the rules
controls:
	ldx fire
	lda INPT4
	eor #$80
	and #$80
	sta fire
	lda SWCHB           ; Reset always starts a run
	lsr
	bcc start
	lda mode
	cmp #1
	beq steer
	cpx #0
	bne idle
	lda fire
	beq idle
	lda mode            ; a new press starts a run, but not at once after a crash
	cmp #2
	bne start
	lda wait
	cmp #50
	bcs idle
start:
	lda clock
	eor rng
	sta rng
	lda #0
	ldx #29
wipe:
	sta board,x
	dex
	bpl wipe
	ldx #5
	lda #19
wipe_tail:
	sta tail,x
	dex
	bpl wipe_tail
	lda #0
	sta run
	sta kept
	sta money
	sta points
	sta points+1
	sta score
	sta score+1
	sta score+2
	lda #1
	sta dir
	sta mode
	lda #6
	sta timer
	lda #BOMBS
	sta bombs
	lda #HEAD
	sta hue
idle:
	rts

steer:
	cpx #0
	bne no_bomb
	lda fire
	beq no_bomb
	jsr bomb
no_bomb:
	ldx #1
	bit SWCHA           ; bit 7 right, bit 6 left, low when pushed
	bpl turn
	ldx #255
	bvc turn
	rts
turn:                   ; to X. Scores the run so far; the way you already go does nothing
	cpx dir
	beq idle
	stx dir
	lda #SFX_TURN
	ldx #0
	jsr play
	sed
	clc
	lda score
	adc points+1
	sta score
	lda score+1
	adc points
	sta score+1
	lda score+2
	adc #0
	cmp #$10            ; five digits
	bcc fits
	lda #$99
	sta score
	sta score+1
	lda #$09
fits:
	sta score+2
	cld
	lda high            ; is it the best?
	cmp score
	lda high+1
	sbc score+1
	lda high+2
	sbc score+2
	bcs not_best
	ldx #2
best:
	lda score,x
	sta high,x
	dex
	bpl best
not_best:
	lda #0
	sta run
	sta points
	sta points+1
unarmed:
	rts

bomb:                   ; every block becomes a coin; with no blocks the bomb is kept
	lda bombs
	beq unarmed
	ldy #0
	ldx #29
bomb_row:
	lda board,x
	and #$C0
	cmp #$40
	bne not_block
	lda board,x
	eor #$C0
	sta board,x
	iny
not_block:
	dex
	bpl bomb_row
	tya
	beq unarmed
	dec bombs
	lda #SFX_BOMB
	ldx #1
	; on into play

play:                   ; sound A on voice X
	sta sfx,x
	lda #1
	sta sfxt,x
	rts

step:
	sed
	clc
	lda run
	adc #1
	sta run
	clc
	adc points+1
	sta points+1
	lda points
	adc #0
	sta points
	cld
	ldx #0
scroll:
	lda board+1,x
	sta board,x
	inx
	cpx #29
	bne scroll
	; the new row: 90 blocks to 9 coins to 1 bank, in columns 2 to 37
	jsr random8         ; column = 2 + random * 36 / 256
	sta tmp
	lsr
	lsr
	lsr
	adc tmp             ; random * 9 / 8, rounded by the carry
	ror
	lsr
	lsr                 ; / 8 more
	clc
	adc #2
	sta board+29
	jsr random8
	sta tmp
	jsr random8
	ldy tmp
	ldx #$40
	cpy #$19            ; under $199A of $10000 is a tenth
	bcc special
	bne plain
	cmp #$9A
	bcs plain
special:
	ldx #$80
	cpy #$02            ; under $028F is a hundredth
	bcc rich
	bne plain
	cmp #$8F
	bcs plain
rich:
	ldx #$C0
plain:
	txa
	ora board+29
	sta board+29
	; the jet
	ldx #4
follow:
	lda tail,x
	sta tail+1,x
	dex
	bpl follow
	clc
	lda tail
	adc dir
	sta tail
	beq crash
	cmp #39
	bcs crash
	eor board+7         ; 0 in the low bits when the columns match
	tax
	and #$3F
	bne missed
	txa
	and #$C0            ; the charm
	beq missed
	cmp #$80
	bcc crash
	bne at_bank
	sed
	lda money
	adc #0              ; the carry is set
	bcc rich_enough
	lda #$99
rich_enough:
	sta money
	cld
	lda #SFX_COIN
	bne say             ; always
at_bank:
	lda money
	jsr deposit
	lda #0
	sta money
	lda #SFX_BANK
say:
	ldx #1
	jmp play
missed:
	rts

crash:                  ; half of the money is banked, rounded down
	lda money
	lsr
	pha
	and #8              ; an odd ten came down as 8 and not 5
	beq even
	pla
	sec
	sbc #3
	pha
even:
	pla
	sta kept
	jsr deposit
	lda #0
	sta money
	sta points          ; with money and kept this reads as a whole number
	lda #2
	sta mode
	lda #75
	sta wait
	lda #SFX_DEATH
	ldx #0
	jmp play

deposit:
	sed
	clc
	adc bank
	sta bank
	lda bank+1
	adc #0
	sta bank+1
	lda bank+2
	adc #0
	and #$0F
	sta bank+2
	cld
	rts

random8:                ; a 32 bit shift register, 8 steps
	ldx #8
shift:
	lsr rng+3
	ror rng+2
	ror rng+1
	ror rng
	bcc no_tap
	lda rng+3
	eor #$A3
	sta rng+3
no_tap:
	dex
	bne shift
	lda rng
	rts

sounds:
	ldx #1
voice:
	ldy sfx,x
	beq hush
	dec sfxt,x
	bne next_voice
	lda SFX,y           ; frames, 0 to end
	beq ended
	sta sfxt,x
	lda SFX+1,y
	sta AUDV0,x
	lsr
	lsr
	lsr
	lsr
	sta AUDC0,x
	lda SFX+2,y
	sta AUDF0,x
	iny
	iny
	iny
	sty sfx,x
	bne next_voice      ; always
ended:
	sta sfx,x
hush:
	lda #0
	sta AUDV0,x
next_voice:
	dex
	bpl voice
	rts

; ------------------------------------------------------------------------------------------------ text
hud:                    ; the score, the money and the bombs; then where the tail goes
	ldx #score
	ldy #0
	jsr number
	lda #SPACE
	sta ch+5
	sta ch+8
	lda money
	lsr
	lsr
	lsr
	lsr
	bne tens
	lda #SPACE
tens:
	sta ch+6
	lda money
	and #15
	sta ch+7
	lda bombs
	sta ch+9
	jsr build
	lda #SCORE_COLOR
	sta c1
	lda #COIN
	sta c2
	lda #HEAD_FLASH
	sta c3
	lda #2
	sta tall
	lda #0
	sta fade
	sta hm+5
	ldx #4
moves:
	lda tail+1,x
	sec
	sbc tail,x
	asl
	asl
	asl
	asl
	asl
	asl
	sta hm,x
	dex
	bpl moves
	lda tail+5
	asl
	asl
	ldx #0
	jmp place

number:                 ; five digits from the three bytes at X, to ch + Y, without leading zeros
	lda 2,x
	and #15
	sta ch,y
	lda 1,x
	lsr
	lsr
	lsr
	lsr
	sta ch+1,y
	lda 1,x
	and #15
	sta ch+2,y
	lda 0,x
	lsr
	lsr
	lsr
	lsr
	sta ch+3,y
	lda 0,x
	and #15
	sta ch+4,y
	ldx #4
leading:
	lda ch,y
	bne number_done
	lda #SPACE
	sta ch,y
	iny
	dex
	bne leading
number_done:
	rts

build:                  ; ch to tb, about 1000 cycles
	lda #<FONT
	sta fn
	lda #<FONT_BACK
	sta fr
	lda #>FONT
	sta fn+1
	lda #>FONT_BACK
	sta fr+1
	ldx #4
build_row:
;BUILD
	clc
	lda fn
	adc #GLYPHS
	sta fn
	bcc same_page
	inc fn+1
	clc
same_page:
	lda fr
	adc #GLYPHS
	sta fr
	bcc same_page_too
	inc fr+1
same_page_too:
	dex
	bmi built
	jmp build_row
built:
	rts

text:                   ; shows tb: 5 rows of `tall` lines, each with a dark line under it
	ldx #4
	lda tall
	sta lc
text_line:
	sta WSYNC
	ldy c1
	sty COLUPF
	lda tb,x
	sta PF0
	lda tb+5,x
	sta PF1
	lda tb+10,x
	sta PF2             ; 27
	lda tb+15,x
	sta PF0             ; 34: the left half's PF0 is past
	ldy c2
	lda tb+20,x
	sta PF1             ; 44
	lda tb              ; 3 cycles
	sty COLUPF          ; 50: in the gap before cell 5
	lda tb+25,x
	sta PF2             ; 57
	ldy c3
	dec lc
	sty COLUPF          ; 68: in the gap before cell 9
	bne text_line
	lda #0
	sta WSYNC
	sta PF0
	sta PF1
	sta PF2
	clc
	lda c1
	adc fade
	sta c1
	clc
	lda c2
	adc fade
	sta c2
	lda tall
	sta lc
	dex
	bpl text_line
	rts

show_cards:             ; A: the place in CARDS
	sta card
next_card:
	sta WSYNC
	lda #CARD_TIME
	sta TIM64T
	ldx card
	lda CARDS,x         ; lines to a row, 0 to end
	beq cards_done
	sta tall
	lda CARDS+1,x
	sta fade
	ldy #0
label:
	lda CARDS+5,x
	sta ch,y
	inx
	iny
	cpy #10
	bne label
	ldx card
	lda CARDS+4,x       ; the number to show, or 0 for ten letters
	beq letters
	tax
	ldy #5
	jsr number
letters:
	jsr build
	ldx card
	lda CARDS+2,x
	sta c1
	lda CARDS+3,x
	sta c2
	sta c3
	txa
	clc
	adc #15
	sta card
card_wait:
	lda INTIM
	bne card_wait
	jsr text
	jmp next_card
cards_done:
	ldy CARDS+1,x       ; lines left
fill:
	sta WSYNC
	dey
	bne fill
	jmp after

; ------------------------------------------------------------------------------------------------ the board
screen:
	sta WSYNC
	jsr text
	; row 1, ahead of time: the kernel gets each row ready during the one before
	ldy board+1
	tya
	and #$3F
	tax
	lda REG,x
	sta nreg
	lda LEFT,x
	sta nv1
	lda RIGHT,x
	sta nv2
	tya
	asl
	rol
	rol
	and #3
	sta nty
	tay
	lda COLORS,y
	sta nc0
	sta WSYNC
	lda #1
	sta row
	lda #0
	sta reg
	sta nhue
	sta GRP0
	ldy #5
enter:                  ; get to cycle 58 or so of this line
	dey
	bne enter
	nop
	nop
	nop
	nop
	nop
	nop
	nop
	lda #2              ; the left wall, once the beam is past it
	sta ENAM1
	ldx #0
	lda nv1
	ldy #0
	jmp row_top
;DATA
.org $FAC0
row_top:                ; line 0. In: cycle 71, Y 0, X the old row's register, A = nv1
	sty PF0,x           ; 75: past the last column a charm can be in
	sta HMOVE           ; 2
	sty GRP1            ; 5: no right wall on this line, and player 0 takes the shape set for this row
	ldx nhue
	stx COLUP0          ; 11
	ldx nreg
	sta PF0,x           ; 18
	lda nc0
	sta COLUPF          ; 24
	stx reg
	lda nv1
	sta v1              ; 33
	lda nty
	sta ty
	ldy nv2
	nop                 ; 44
	sty PF0,x           ; 48: the one cycle that suits PF0, PF1 and PF2 alike
	sty v2
	inc row

	sta WSYNC           ; line 1
	lda #$F0
	sta GRP1
	ldy ty
	lda COLORS+4,y
	sta COLUPF          ; 15
	lda v1
	sta PF0,x           ; 22
	ldy v2
;WAIT19
	sty PF0,x           ; 48
	ldx row
	lda board,x
	sta charm
	and #$3F
	sta ncol

	sta WSYNC           ; line 2
	ldy ty
	lda COLORS+8,y
	sta COLUPF          ; 10
	ldx reg
	lda v1
	sta PF0,x           ; 20
	ldy v2
	lda charm
	asl
	rol
	rol
	and #3
	sta nty             ; 37
;WAIT7
	sty PF0,x           ; 48
	ldx ncol
	lda REG,x
	sta nreg
	lda LEFT,x
	sta nv1

	sta WSYNC           ; line 3
	ldy ty
	lda COLORS+12,y
	sta COLUPF
	ldx reg
	lda v1
	sta PF0,x           ; 20
	ldy v2
;WAIT21
	sty PF0,x           ; 48
	ldx ncol
	lda RIGHT,x
	sta nv2
	ldy nty
	lda COLORS,y
	sta nc0

	sta WSYNC           ; line 4
	ldy ty
	lda COLORS+16,y
	sta COLUPF
	ldx reg
	lda v1
	sta PF0,x           ; 20
	ldy v2
;WAIT21
	sty PF0,x           ; 48
	ldx row
	lda SHAPE,x
	sta GRP0            ; shown when GRP1 is next written
	ldy MOVE,x
	lda hm,y
	sta HMP0

	sta WSYNC           ; line 5
	ldy ty
	lda COLORS+20,y
	sta COLUPF
	ldx reg
	lda v1
	sta PF0,x           ; 20
	ldy v2              ; 23
	lda row
	cmp #7
	bne not_head
	lda hue
	jmp head_done
not_head:
	lda tmp
	lda #TAIL_COLOR
head_done:              ; 36 either way
	sta nhue
;WAIT5
	sty PF0,x           ; 48
	lda row
	cmp #30
	beq bottom
	nop
	nop
	nop
	nop
	lda nv1
	ldy #0
	jmp row_top
bottom:
	lda #0
	sta WSYNC
	sta PF0
	sta PF1
	sta PF2
	sta ENAM1
	sta GRP0
	sta GRP1
	sta GRP0
	jmp after

;TABLES

.org $FFFC
	.word boot
	.word boot
