; ---------------------------------------------------------------------------
; MID-FRAME SKY PALETTE SPLIT (patched into the NES build by build-nes.sh).
; See assets/nes_skysplit.py and DESIGN.md "Final split-prototype sky".
;
; A hidden sprite 0 (OAM slot 0, behind the background) trips the sprite-0 hit
; flag on scan line 31, the last line of the first sky tile row. The NMI then
; waits for it and, in the horizontal blank at the end of lines 31, 39 and 47,
; rewrites P1 colours 1 and 2 (palette RAM $3F05/$3F06), so the alternating-line
; sky changes hue every eight lines: dark blue -> violet -> pink -> rose.
;
; Each write sequence is 32 cycles with no loop and no variable work:
;   STX PPUADDR ($3F)  STY PPUADDR ($05)  colour 1  colour 2
;   PPUADDR hi, lo = the VRAM address of the NEXT line's first tile.
; Rewriting PPUADDR also rewrites the PPU's v register, which is why the last
; two writes restore it: fine Y 0 and coarse Y 4/5/6 are reachable with two
; writes (fine Y >= 4 is not), so the splits sit on multiples of eight lines.
; The NMI's own scroll writes ran before this, so t is rewritten by the next
; vblank and nothing here leaks into the following frame.
;
; Spacing: 8 lines = 909.33 CPU cycles; each sequence is 32, so the delay
; between sequences is 877 (LDA #108 / STA / 108 x DEC+BNE / three LDA zp).
;
; nes_sky_flag ($29): 4 while the sky is visible (also the OAM DMA start, which
; puts shadow slot 63 at hardware slot 0), 0 otherwise. $2A is the delay count.
; ---------------------------------------------------------------------------
nes_sky_flag:	EQU $29
nes_sky_cnt:	EQU $2A

nes_sky_init:			; upload sprite tile $FE: one opaque pixel, top left
	LDA #0
	STA PPUCTRL
	BIT PPUSTATUS
nes_sky_init_vb:
	BIT PPUSTATUS
	BPL nes_sky_init_vb
	LDA #$0F
	STA PPUADDR
	LDA #$E0
	STA PPUADDR
	LDA #$80
	STA PPUDATA
	LDA #0
	LDX #31
nes_sky_init_z:
	STA PPUDATA
	DEX
	BNE nes_sky_init_z
	LDA ppu_ctrl
	STA PPUCTRL
	RTS

nes_sky_on:
	LDA #24			; OAM DMA start: slot 58 -> hardware slot 0, order kept
	STA nes_sky_flag
	RTS

nes_sky_off:
	LDA #0
	STA nes_sky_flag
	RTS

nes_sky_delay:			; A = count: 8*A + 16 cycles, plus 5 of padding (JSR/RTS and
	STA nes_sky_cnt		; the caller's LDA # are inside the 16)
nes_sky_dl:
	DEC nes_sky_cnt
	BNE nes_sky_dl
	LDA nes_sky_cnt
	NOP
	RTS

nes_sky_split:
	BIT mode		; forced-blank redraw: the NMI skipped its picture work
	BMI nes_sky_rts
	LDA nes_sky_flag
	BEQ nes_sky_rts
	LDA ppu_mask
	AND #$18
	BNE nes_sky_go
nes_sky_rts:
	RTS
nes_sky_go:
	LDA #30			; stage the hit sprite in shadow slot 58 for the NEXT
	STA $02E8		; frame's DMA (slots 56-58 are never reserve hats; the
	LDA #$FE		; hats rewrite them, so this is redone every frame)
	STA $02E9
	LDA #$20		; behind the background
	STA $02EA
	LDA #204		; x puts the hit near dot 206 (the sequences are longer now)
	STA $02EB
	LDX #$3F
	LDY #$05
nes_sky_clr:			; the flag from LAST frame's hit stays set until the
	BIT PPUSTATUS		; pre-render line; waiting for it to clear first is
	BVS nes_sky_clr		; what stops the splits running in vblank
nes_sky_wait:
	BIT PPUSTATUS
	BVS nes_sky_hit
	BPL nes_sky_wait	; no hit yet and still in the picture: keep waiting
	LDA #0			; vblank came first (nothing opaque under the sprite,
	STA PPUADDR		; e.g. while a screen is still being drawn): give up
	STA PPUADDR		; and put the scroll back
	STA PPUSCROLL
	STA PPUSCROLL
	RTS
nes_sky_hit:
	STX PPUADDR		; line 32: medium blue / dark green; fine Y 0, coarse row 4
	STY PPUADDR
	LDA #$11
	STA PPUDATA
	LDA #$1A
	STA PPUDATA
	LDA #$00
	STA PPUADDR
	LDA #$80
	STA PPUADDR
	LDA #107		; 8 lines (909 cycles) from one sequence start to the next
	JSR nes_sky_delay
	STX PPUADDR		; line 40: dark green / light green  (coarse row 5)
	STY PPUADDR
	LDA #$1A
	STA PPUDATA
	LDA #$2A
	STA PPUDATA
	LDA #$00
	STA PPUADDR
	LDA #$A0
	STA PPUADDR
	LDA #36			; 3 lines to line 43
	JSR nes_sky_delay
	STX PPUADDR		; line 43: light green / yellow  (fine Y 3, coarse row 5)
	STY PPUADDR
	LDA #$2A
	STA PPUDATA
	LDA #$38
	STA PPUDATA
	LDA #$30
	STA PPUADDR
	LDA #$A0
	STA PPUADDR
	LDA #64			; 5 lines to line 48
	JSR nes_sky_delay
	STX PPUADDR		; line 48: back to the base colours
	STY PPUADDR
	LDA #$01
	STA PPUDATA
	LDA #$11		; base colour 2 = medium blue (top of the rainbow)
	STA PPUDATA
	LDA #$00
	STA PPUADDR
	LDA #$C0
	STA PPUADDR
	RTS
