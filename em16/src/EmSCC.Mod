MODULE EmSCC; (* The SoC's emulated Z85C30 SCC, rtl/scc_85c30.v, with
   one channel's pins on standard input and output, with its timing: a character
   at 115200 baud, 10 of top_tang20k.v's DIVISOR (3520 cycles at 40.5
   MHz), its transmit buffer and shift register as the RTL's.

   Registers at $0820-$082F, mirrored every 4 bytes: 0 B control, 1 B data,
   2 A control, 3 A data. Each channel's control port has the SCC's
   register pointer: with the pointer at 0 a write is WR0, which sets it
   (bits 2-0, plus 8 for "point high", bits 5-3 = 001); any other access
   uses the register it names and puts it back to 0. WR2 and WR9 are
   shared.

   What the RTL does, this does: RR0 bit 0 receive character available,
   bit 2 transmit buffer empty, DCD and CTS always asserted; RR1 bit 5
   overrun (WR0 command 6 clears it) and bit 0 all sent; a three-byte
   receive FIFO, filled only while WR3 bit 0 is set; transmit only while
   WR5 bit 3 is set; the receive interrupt (WR1 bits 4-3 = 01 or 10), the
   transmit interrupt (WR1 bit 1, cleared by writing data or WR0 command
   5), MIE (WR9 bit 3), RR3, RR2 from channel B with the status in it (WR9
   bits 0 and 4), and the resets in WR9 bits 7-6.

   The pins are channel B's from a reset: OS16's console is B, the
   carrier's J3. They move to the channel whose receiver (WR3 bit 0) or
   transmitter (WR5 bit 3) was last turned on, so images from before the
   console moved, which use channel A, still run. The other channel has
   none: its transmitter is always empty, and it never receives.

   The baud-rate generators: while WR14 bit 0 is set and bit 1 selects
   PCLK (the SoC's clock; RTxC has no pin), each counts down from its time
   constant (WR13:WR12), a zero count every time constant + 2 cycles. With
   WR15 bit 1 and WR1 bit 0 a zero count latches the channel's
   external/status interrupt (RR3 bit 3 A, bit 0 B; the vector's 101 and
   001), until WR0 command 2. They do not set the serial rate.

   A character typed reaches the FIFO no sooner than a character time
   after the one before, and only if there is room: on the board a fourth
   character waiting is lost (overrun); here the host holds it back, as a
   terminal with flow control would. *)

  IMPORT EmHost;

  CONST A = 1; B = 0;

  VAR
    charTime: INTEGER;              (* 10 bits at 115200 baud: top_tang20k.v's DIVISOR * 10 *)
   ptr, wr1, wr3, wr5, wr12, wr13, wr14, wr15: ARRAY 2 OF INTEGER;
    txIP, extIP: ARRAY 2 OF BOOLEAN;
    zero: ARRAY 2 OF LONGINT;   (* the next zero count *)
    wr2, wr9: INTEGER;
    fifo: ARRAY 3 OF INTEGER;
    count: INTEGER;
    con: INTEGER;                   (* the channel with the pins *)
    overrun, txFull, interactive: BOOLEAN;
    txBuf: INTEGER;
    txFree, txAt, rxNext, nextPoll: LONGINT;

  PROCEDURE ResetChannel(c: INTEGER);
  BEGIN ptr[c] := 0; wr1[c] := 0; wr3[c] := AND(wr3[c], 0FEH); wr5[c] := AND(wr5[c], 61H);
    wr14[c] := AND(wr14[c], 0C3H) + 20H; wr15[c] := 0F8H; txIP[c] := FALSE; extIP[c] := FALSE;
    IF c = con THEN count := 0; overrun := FALSE; txFull := FALSE END
  END ResetChannel;

  PROCEDURE Reset*;
    VAR c: INTEGER;
  BEGIN charTime := 10 * ((EmHost.hz + 57600) DIV 115200);

    FOR c := 0 TO 1 DO
      ptr[c] := 0; wr1[c] := 0; wr3[c] := 0; wr5[c] := 0; wr12[c] := 0; wr13[c] := 0;
      wr14[c] := 30H; wr15[c] := 0F8H; txIP[c] := FALSE; extIP[c] := FALSE; zero[c] := 0
    END;
    con := B; wr2 := 0; wr9 := 0; count := 0; overrun := FALSE; txFull := FALSE; txBuf := 0;
    txFree := 0; txAt := 0; rxNext := 0; nextPoll := 0
  END Reset;

  (* The transmitter, up to cycle now: the buffer goes to the shift
     register in the first cycle it is full (txAt on) and the shift register
     is free (txFree on), and is empty from the next; the shift register
     loads in the cycle after that and is busy for the character's time. *)
  PROCEDURE Send(now: LONGINT);
    VAR t: LONGINT;
  BEGIN
    IF txFull & ODD(wr5[con] DIV 8) THEN
      t := txAt; IF txFree > t THEN t := txFree END;
      IF now > t THEN
        IF interactive THEN EmHost.RawMode END;
        EmHost.Drain(EmHost.out); EmHost.PutChar(txBuf);
        txFull := FALSE; txFree := t + 2 + charTime;
        IF ODD(wr1[con] DIV 2) THEN txIP[con] := TRUE END
      END
    END
  END Send;

  (* Take a character from standard input if the FIFO can. *)
  PROCEDURE Poll(now: LONGINT);
    VAR b: INTEGER;
  BEGIN Send(now);
    IF (count < 3) & ODD(wr3[con]) & (now >= rxNext) THEN
      IF interactive THEN EmHost.RawMode END;
      b := EmHost.ReadIn();
      IF b >= 0 THEN
        fifo[count] := b; INC(count); rxNext := now + charTime;
        EmHost.Str(EmHost.err, "[UART] recv $"); EmHost.Hex(EmHost.err, b, 2); EmHost.Str(EmHost.err, " '");
        IF (b >= 20H) & (b < 7FH) THEN EmHost.Ch(EmHost.err, CHR(b)) ELSE EmHost.Ch(EmHost.err, ".") END;
        EmHost.Ch(EmHost.err, "'"); EmHost.Ln(EmHost.err)
      END
    END;
    nextPoll := now + charTime
  END Poll;

  PROCEDURE Running(c: INTEGER): BOOLEAN;   (* the generator counts *)
  BEGIN RETURN AND(wr14[c], 3) = 3
  END Running;

  PROCEDURE Period(c: INTEGER): LONGINT;
    VAR p: LONGINT;
  BEGIN p := wr13[c]; RETURN p * 256 + wr12[c] + 2
  END Period;

  (* The zero counts up to now, at each the time constant reloaded. *)
  PROCEDURE Count(c: INTEGER; now: LONGINT);
  BEGIN
    WHILE Running(c) & (now >= zero[c]) DO
      IF ODD(wr15[c] DIV 2) & ODD(wr1[c]) THEN extIP[c] := TRUE END;
      zero[c] := zero[c] + Period(c)
    END
  END Count;

  (* Called as time passes, for a program that waits for the IRQ. *)
  PROCEDURE Tick*(now: LONGINT);
  BEGIN Send(now); IF now >= nextPoll THEN Poll(now) END; Count(A, now); Count(B, now)
  END Tick;

  PROCEDURE RxIP(): BOOLEAN;
    VAR m: INTEGER;
  BEGIN m := AND(wr1[con] DIV 8, 3); RETURN ((m = 1) OR (m = 2)) & (count > 0)
  END RxIP;

  PROCEDURE Irq*(): BOOLEAN;
  BEGIN RETURN ODD(wr9 DIV 8) & (RxIP() OR txIP[A] OR extIP[A] OR txIP[B] OR extIP[B])
  END Irq;

  PROCEDURE Pop(): INTEGER;
    VAR r: INTEGER;
  BEGIN r := fifo[0];
    IF count > 0 THEN fifo[0] := fifo[1]; fifo[1] := fifo[2]; DEC(count) END;
    RETURN r
  END Pop;

  PROCEDURE RR(c, n: INTEGER; now: LONGINT): INTEGER;
    VAR r, v: INTEGER;
  BEGIN
    IF (n = 0) OR (n = 4) THEN
      r := 68H;                                   (* Tx underrun, CTS, DCD *)
      IF (c # con) OR ~txFull THEN r := ORA(r, 4) END;
      IF (c = con) & (count > 0) THEN r := ORA(r, 1) END
    ELSIF (n = 1) OR (n = 5) THEN
      r := 6;                                     (* residue code 011 *)
      IF c # con THEN r := 7
      ELSE
        IF overrun THEN r := ORA(r, 20H) END;
        IF ~txFull & (now - 2 >= txFree) THEN r := ORA(r, 1) END
      END
    ELSIF (n = 2) OR (n = 6) THEN
      IF (c = A) OR ~ODD(wr9) THEN r := wr2
      ELSE
        IF RxIP() & (con = A) THEN v := 6 ELSIF txIP[A] THEN v := 4 ELSIF extIP[A] THEN v := 5
        ELSIF RxIP() THEN v := 2 ELSIF txIP[B] THEN v := 0 ELSIF extIP[B] THEN v := 1 ELSE v := 3
        END;
        IF ODD(wr9 DIV 16) THEN               (* status high: V4-V6, reversed *)
          r := AND(wr2, 8FH) + (v MOD 2) * 40H + (v DIV 2 MOD 2) * 20H + (v DIV 4) * 10H
        ELSE r := AND(wr2, 0F1H) + v * 2
        END
      END
    ELSIF (n = 3) OR (n = 7) THEN
      r := 0;
      IF c = A THEN
        IF RxIP() & (con = A) THEN r := ORA(r, 20H) END;
        IF txIP[A] THEN r := ORA(r, 10H) END;
        IF extIP[A] THEN r := ORA(r, 8) END;
        IF RxIP() & (con = B) THEN r := ORA(r, 4) END;
        IF txIP[B] THEN r := ORA(r, 2) END;
        IF extIP[B] THEN r := ORA(r, 1) END
      END
    ELSIF n = 8 THEN IF c = con THEN r := Pop() ELSE r := 0 END
    ELSIF (n = 9) OR (n = 13) THEN r := wr13[c]
    ELSIF (n = 10) OR (n = 14) THEN r := 0
    ELSIF n = 12 THEN r := wr12[c]
    ELSE r := AND(wr15[c], 0FAH)
    END;
    RETURN r
  END RR;

  (* An access ending at cycle now: the SCC sees it 2 cycles before (cs) *)
  PROCEDURE Read*(reg: INTEGER; now: LONGINT): INTEGER;
    VAR c, r: INTEGER;
  BEGIN reg := AND(reg, 3); c := reg DIV 2; Poll(now - 2);
    IF ODD(reg) THEN IF c = con THEN r := Pop() ELSE r := 0 END
    ELSE r := RR(c, ptr[c], now); ptr[c] := 0
    END;
    RETURN r
  END Read;

  PROCEDURE TxData(c, data: INTEGER; now: LONGINT);
  BEGIN
    IF c = con THEN txBuf := data; txFull := TRUE; txAt := now - 1; txIP[c] := FALSE
    ELSIF ODD(wr1[c] DIV 2) THEN txIP[c] := TRUE
    END
  END TxData;

  (* Channel c's receiver or transmitter turned on: the pins go to it.
     What the other channel had received is lost; a character waiting in
     the transmit buffer goes out once c's transmitter is on. *)
  PROCEDURE Follow(c: INTEGER);
  BEGIN
    IF c # con THEN con := c; count := 0; overrun := FALSE END
  END Follow;

  PROCEDURE Write*(reg, data: INTEGER; now: LONGINT);
    VAR c, n, cmd: INTEGER;
  BEGIN reg := AND(reg, 3); c := reg DIV 2; Send(now - 1);
    IF ODD(reg) THEN TxData(c, data, now)
    ELSIF ptr[c] = 0 THEN                         (* WR0 *)
      cmd := AND(data DIV 8, 7); n := AND(data, 7);
      IF cmd = 1 THEN n := n + 8 END;
      ptr[c] := n;
      IF cmd = 2 THEN extIP[c] := FALSE
      ELSIF cmd = 5 THEN txIP[c] := FALSE
      ELSIF (cmd = 6) & (c = con) THEN overrun := FALSE
      END
    ELSE n := ptr[c]; ptr[c] := 0;
      IF n = 1 THEN wr1[c] := data
      ELSIF n = 2 THEN wr2 := data
      ELSIF n = 3 THEN wr3[c] := data; IF ODD(data) THEN Follow(c) END
      ELSIF n = 5 THEN wr5[c] := data; IF ODD(data DIV 8) THEN Follow(c) END
      ELSIF n = 8 THEN TxData(c, data, now)
      ELSIF n = 9 THEN
        cmd := data DIV 40H;
        IF cmd = 1 THEN ResetChannel(B)
        ELSIF cmd = 2 THEN ResetChannel(A)
        ELSIF cmd = 3 THEN ResetChannel(A); ResetChannel(B)
        END;
        IF cmd = 3 THEN wr9 := 0 ELSE wr9 := AND(data, 3FH) END
      ELSIF n = 12 THEN wr12[c] := data
      ELSIF n = 13 THEN wr13[c] := data
      ELSIF n = 14 THEN
        IF ~Running(c) & (AND(data, 3) = 3) THEN zero[c] := now + Period(c) - 1 END;
        wr14[c] := data
      ELSIF n = 15 THEN wr15[c] := data
      END                                         (* WR4, WR6, WR7, WR10, WR11: no effect *)
    END;
    IF ~ODD(wr1[A] DIV 2) THEN txIP[A] := FALSE END;
    IF ~ODD(wr1[B] DIV 2) THEN txIP[B] := FALSE END;
    IF ~ODD(wr1[A]) THEN extIP[A] := FALSE END;
    IF ~ODD(wr1[B]) THEN extIP[B] := FALSE END
  END Write;

BEGIN Reset; interactive := EmHost.IsTTY() # 0;
  IF ~interactive THEN EmHost.NonBlock END
END EmSCC.
