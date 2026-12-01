; mini816fd.s - a boot ROM for em16 -mini816 -disk0 that drives the
; floppy disk controller as Mini816 software does: the 82077AA at $C030
; in non-DMA mode, polled, its INT on the VIA's CB2 (an input, its rising
; edge). test/mini816fd.sh gives it a 1.44M image whose sector s (in
; track, side, sector order) holds byte i as i + s.
;   1. Out of reset (DOR $1C): INT, CB2's flag set; MSR $80.
;   2. SENSE INTERRUPT STATUS four times: ST0 $C0-$C3, the drives' ready
;      changes.
;   3. VERSION: $90.
;   4. SPECIFY (ND), RECALIBRATE: CB2's flag; SENSE INTERRUPT STATUS:
;      ST0 $20, cylinder 0.
;   5. SEEK to cylinder 1: CB2's flag, ST0 $20, cylinder 1. DIR's disk
;      changed bit then clear with a disk in; set without one: "none".
;   6. READ DATA, cylinder 1, head 1, sector 5 (sector 58 of the image):
;      byte i i + 58; with no TC, ST0 $44 (abnormal, head 1), ST1 $80
;      (end of cylinder), and C, H, R as the chip leaves them with MT
;      off: the next cylinder, head 1, sector 1.
;   7. WRITE DATA there, byte i as i EOR $A5, and READ DATA again: the
;      same.
; It prints "mini816fd: ok", "mini816fd: none", or "mini816fd: fail"
; and the check's number, and stops (STP).

                cpu = "65C816"
                org = $E000

via_pcr         = $C00C
via_ifr         = $C00D
scc_actl        = $C012
scc_adat        = $C013
fdc_dor         = $C032
fdc_msr         = $C034
fdc_fifo        = $C035
fdc_dir         = $C037
fdc_ccr         = $C037

st0             = $10
buf             = $1000         ; a sector
res             = $20           ; a command's result bytes

reset:          clc
                xce
                sep #$20
                rep #$10
                longa = off
                longi = on
                ldx #$01FF
                txs
                ldx #scc_init           ; channel A: 8N1, x16, BRG from PCLK, TC 0
.init:          lda 0,x
                cmp #$FF
                beq .inited
                sta scc_actl
                inx
                bra .init
.inited:        ldx #s_hello
                jsr puts
                lda #$40                ; CB2 an input, its rising edge
                sta via_pcr

; --- 1. out of reset --------------------------------------------------------

                stz fdc_dor
                lda #$08
                sta via_ifr
                lda #$1C                ; drive 0's motor, INT on, out of reset
                sta fdc_dor
                jsr int
                bcs .c1b
                lda fdc_msr
                cmp #$80
                beq .c2
.c1b:           lda #1
                jmp fail

; --- 2. the four drives' ready changes --------------------------------------

.c2:            ldy #$C0
.sense:         lda #$08
                jsr wr
                jsr rd
                sta st0
                jsr rd
                cpy st0
                beq .c2n
                lda #2
                jmp fail
.c2n:           iny
                cpy #$C4
                bne .sense

; --- 3. VERSION -------------------------------------------------------------

                lda #$10
                jsr wr
                jsr rd
                cmp #$90
                beq .c4
                lda #3
                jmp fail

; --- 4. SPECIFY, RECALIBRATE ------------------------------------------------

.c4:            stz fdc_ccr             ; 500K
                lda #$03
                jsr wr
                lda #$DF
                jsr wr
                lda #$03                ; head load 1, ND
                jsr wr
                lda #$07
                jsr wr
                lda #$00
                jsr wr
                jsr int
                bcs .c4b
                ldx #0
                jsr sensed
                bcc .c5
.c4b:           lda #4
                jmp fail

; --- 5. SEEK to cylinder 1, the disk changed bit ----------------------------

.c5:            lda #$0F
                jsr wr
                lda #$00
                jsr wr
                lda #$01
                jsr wr
                jsr int
                bcs .c5b
                ldx #1
                jsr sensed
                bcs .c5b
                bit fdc_dir
                bpl .c6
                ldx #s_none
                jsr puts
                stp
.c5b:           lda #5
                jmp fail

; --- 6. READ DATA -----------------------------------------------------------

.c6:            jsr read
                bcs .c6b
                ldx #0
                lda #58
.c6c:           cmp buf,x
                bne .c6b
                inc a
                inx
                cpx #512
                bne .c6c
                bra .c7
.c6b:           lda #6
                jmp fail

; --- 7. WRITE DATA, and READ it again ---------------------------------------

.c7:            ldx #0
.c7a:           txa
                eor #$A5
                sta buf,x
                inx
                cpx #512
                bne .c7a
                lda #$45
                jsr wr
                jsr chs
                ldx #buf
.c7w:           lda fdc_msr
                bpl .c7w
                bit #$20                ; still executing
                beq .c7r
                lda 0,x
                sta fdc_fifo
                inx
                bra .c7w
.c7r:           jsr result
                bcs .c7b
                ldx #0
.c7c:           stz buf,x
                inx
                cpx #512
                bne .c7c
                jsr read
                bcs .c7b
                ldx #0
.c7d:           txa
                eor #$A5
                cmp buf,x
                bne .c7b
                inx
                cpx #512
                bne .c7d
                ldx #s_ok
                jsr puts
                stp
.c7b:           lda #7
                jmp fail

fail:           pha
                ldx #s_fail
                jsr puts
                pla
                jsr hex
                lda #13
                jsr putc
                lda #10
                jsr putc
                stp

; READ DATA of cylinder 1, head 1, sector 5 into buf: C set if the
; result is not as without TC
read:           lda #$46
                jsr wr
                jsr chs
                ldx #buf
.rd:            lda fdc_msr
                bpl .rd
                bit #$20
                beq result
                lda fdc_fifo
                sta 0,x
                inx
                bra .rd

; the result phase: ST0 $44, ST1 $80, ST2 0, C 2, H 1, R 1, N 2
result:         ldx #0
.res:           jsr rd
                sta res,x
                inx
                cpx #7
                bne .res
                ldx #0
.cmp:           lda res,x
                cmp r_end,x
                bne .no
                inx
                cpx #7
                bne .cmp
                clc
                rts
.no:            sec
                rts

; head 1 of drive 0, cylinder 1, head 1, sector 5, 512 bytes, EOT 5, GPL, DTL
chs:            ldx #0
.chs:           lda c_chs,x
                jsr wr
                inx
                cpx #8
                bne .chs
                rts

; SENSE INTERRUPT STATUS after a seek: C clear if ST0 $20 and cylinder X
sensed:         lda #$08
                jsr wr
                jsr rd
                cmp #$20
                bne .bad
                jsr rd
                sta st0
                cpx st0
                bne .bad
                clc
                rts
.bad:           sec
                rts

; CB2's flag, waited for and cleared: C set if it never came
int:            ldy #0
.wait:          lda via_ifr
                and #$08
                bne .got
                dey
                bne .wait
                sec
                rts
.got:           lda #$08
                sta via_ifr
                clc
                rts

wr:             pha
.wr:            lda fdc_msr
                and #$C0
                cmp #$80
                bne .wr
                pla
                sta fdc_fifo
                rts

rd:             lda fdc_msr
                and #$C0
                cmp #$C0
                bne rd
                lda fdc_fifo
                rts

nmi:
irq:            rti

putc:           pha
.wt:            lda scc_actl
                and #$04
                beq .wt
                pla
                sta scc_adat
                rts

puts:           lda 0,x
                beq .done
                jsr putc
                inx
                bra puts
.done:          rts

hex:            pha
                lsr a
                lsr a
                lsr a
                lsr a
                jsr .nib
                pla
.nib:           and #$0F
                cmp #10
                bcc .dig
                adc #6
.dig:           adc #$30
                jmp putc

c_chs:          data.b $04, 1, 1, 5, 2, 5, $1B, $FF
r_end:          data.b $44, $80, 0, 2, 1, 1, 2

scc_init:       data.b 9, $C0, 4, $44, 3, $C1, 5, $6A, 11, $50, 12, 0, 13, 0, 14, $03, $FF

s_hello:        text.0 "mini816fd test", 13, 10
s_ok:           text.0 "mini816fd: ok", 13, 10
s_none:         text.0 "mini816fd: none", 13, 10
s_fail:         text.0 "mini816fd: fail "

                fill $FFEA-pc, $FF
                data.w nmi
                fill $FFEE-pc, $FF
                data.w irq
                fill $FFFC-pc, $FF
                data.w reset, reset
