--  Smoke run with contracts on (-gnata): calls every library unit and
--  checks the item 2 and item 3 cases (docs/DESIGN.md, section 7). Prints one line
--  per group and "smoke: PASS" only when every check holds.

with Ada.Command_Line;
with Ada.Streams;        use Ada.Streams;
with Ada.Text_IO;        use Ada.Text_IO;
with Interfaces;         use Interfaces;
with Neuralese;          use Neuralese;
with Neuralese.Floats;   use Neuralese.Floats;
with Neuralese.Messages; use Neuralese.Messages;
with Neuralese.Scaled;   use Neuralese.Scaled;
with Neuralese.Vectors;  use Neuralese.Vectors;
with Item3_Tests;
with Item5_Tests;

procedure Smoke is

   Checks, Failures : Natural := 0;

   procedure Check (Cond : Boolean; Name : String) is
   begin
      Checks := Checks + 1;
      if not Cond then
         Failures := Failures + 1;
         Put_Line ("FAIL: " & Name);
      end if;
   end Check;

   function Img (N : Long_Long_Integer) return String is
      S : constant String := Long_Long_Integer'Image (N);
   begin
      return S (S'First + 1 .. S'Last);
   end Img;

   --  Deterministic test numbers (64-bit LCG, Knuth MMIX constants).
   Seed : Unsigned_64 := 16#5EED_0000_0000_0001#;
   function Next return Unsigned_64 is
   begin
      Seed := Seed * 6364136223846793005 + 1442695040888963407;
      return Seed;
   end Next;
   function Rand_Mantissa return Mantissa is
     (Mantissa (Long_Long_Integer (Shift_Right (Next, 33) mod (2 ** 31 + 1))
                - 2 ** 30));

   Bound : constant Long_Long_Integer := Mantissa_Bound;

   ---------------------------------------------------------------------
   procedure Test_Rounding is
   begin
      Check (Shift_Right_Even (5, 1) = 2, "2.5 -> 2");
      Check (Shift_Right_Even (7, 1) = 4, "3.5 -> 4");
      Check (Shift_Right_Even (3, 1) = 2, "1.5 -> 2");
      Check (Shift_Right_Even (1, 1) = 0, "0.5 -> 0");
      Check (Shift_Right_Even (-5, 1) = -2, "-2.5 -> -2");
      Check (Shift_Right_Even (-7, 1) = -4, "-3.5 -> -4");
      Check (Shift_Right_Even (-1, 1) = 0, "-0.5 -> 0");
      Check (Shift_Right_Even (11, 2) = 3, "2.75 -> 3");
      Check (Shift_Right_Even (9, 2) = 2, "2.25 -> 2");
      Check (Shift_Right_Even (2 ** 62, 63) = 0, "2**62 / 2**63 -> 0");
      Check (Shift_Right_Even (2 ** 62, 62) = 1, "2**62 / 2**62 -> 1");
      Check (Shift_Right_Even (-(2 ** 62), 0) = -(2 ** 62), "shift 0");
      Check (Compare ((1, 0), (2, -1)) = 0, "compare equal across exp");
      Check (Compare ((1, 320), (2 ** 62, -320)) = 1, "compare far exps");
      Check (Compare ((-1, 320), (2 ** 62, -320)) = -1, "compare sign");
      Check (Compare ((3, 1), (5, 0)) = 1, "compare 6 > 5");
      Check (Compare ((0, 5), (0, -5)) = 0, "compare zeros");
      Check (Compare ((-3, -320), (-1, 320)) = 1, "compare negatives");
      Put_Line ("rounding and compare: done");
   end Test_Rounding;

   ---------------------------------------------------------------------
   procedure Exhaustive (Kind : Dtype; Label : String) is
      One_B   : Bits_Array (0 .. 0);
      Back    : Bits_Array (0 .. 0);
      M       : Mantissa_Array (0 .. 0);
      E       : Exponent;
      Fl, Rd  : Natural;
      S       : Status;
      Exact, Errors, Bad : Natural := 0;
      Neg_Zero : constant Unsigned_64 := 16#8000#;
   begin
      for B in Unsigned_64 range 0 .. 16#FFFF# loop
         One_B (0) := B;
         Import (Kind, One_B, M, E, Fl, Rd, S);
         if S.Code in Not_A_Number | Infinite then
            Errors := Errors + 1;
         elsif S.Code /= Ok or else Fl /= 0 or else Rd /= 0 then
            Bad := Bad + 1;
         else
            Export (Kind, M, E, Back, Fl, S);
            if S.Code = Ok
              and then (Back (0) = B or else (B = Neg_Zero and then Back (0) = 0))
            then
               Exact := Exact + 1;
            else
               Bad := Bad + 1;
            end if;
         end if;
      end loop;
      Check (Bad = 0, Label & " exhaustive: no bad pattern");
      Check (Exact + Errors = 65_536, Label & " exhaustive: all counted");
      Put_Line (Label & " exhaustive: 65536 patterns, "
                & Img (Long_Long_Integer (Exact)) & " finite exact, "
                & Img (Long_Long_Integer (Errors)) & " NaN/Inf errors, "
                & Img (Long_Long_Integer (Bad)) & " bad");
   end Exhaustive;

   procedure Test_F32_Sample is
      One_B, Back : Bits_Array (0 .. 0);
      M  : Mantissa_Array (0 .. 0);
      E  : Exponent;
      Fl, Rd : Natural;
      S  : Status;
      N, Exact : Natural := 0;
      B  : Unsigned_64;
   begin
      --  Every finite exponent field, both signs, 64 fractions each.
      for Ex in Unsigned_64 range 0 .. 254 loop
         for K in 1 .. 64 loop
            B := Shift_Left (Ex, 23) or (Next and 16#7F_FFFF#);
            if K mod 2 = 0 then
               B := B or 16#8000_0000#;
            end if;
            if K = 1 then
               B := Shift_Left (Ex, 23);  --  power of two (or zero)
            end if;
            One_B (0) := B;
            Import (F32, One_B, M, E, Fl, Rd, S);
            Export (F32, M, E, Back, Fl, S);
            N := N + 1;
            if S.Code = Ok and then Back (0) = B then
               Exact := Exact + 1;
            end if;
         end loop;
      end loop;
      Check (Exact = N, "f32 sample round trip");
      Put_Line ("f32 sample: " & Img (Long_Long_Integer (N)) & " patterns, "
                & Img (Long_Long_Integer (Exact)) & " exact");
   end Test_F32_Sample;

   ---------------------------------------------------------------------
   procedure Test_Huge is
      B8   : Bits_Array (0 .. 7);
      Back : Bits_Array (0 .. 7);
      M    : Mantissa_Array (0 .. 7);
      E    : Exponent;
      Fl, Rd : Natural;
      S    : Status;
      Cases : Natural := 0;
   begin
      --  bf16 maximum (about 3.39e38) among values near 1.
      B8 := [16#3F80#, 16#3F81#, 16#BF80#, 16#7F7F#, 16#3FC0#, 16#4000#,
             16#3F00#, 16#BFFF#];
      Import (BF16, B8, M, E, Fl, Rd, S);
      Check (S.Code = Ok, "bf16 max imports");
      Check (Fl = 7 and then Rd = 7, "bf16 max: the seven small values flush");
      Export (BF16, M, E, Back, Fl, S);
      Check (S.Code = Ok and then Back (3) = 16#7F7F#, "bf16 max exact");
      Cases := Cases + 1;

      --  f16 maximum 65504 among values near 1: ratio < 2**30, no flush.
      B8 := [16#3C00#, 16#3C01#, 16#BC00#, 16#7BFF#, 16#3E00#, 16#4000#,
             16#3800#, 16#BFFF#];
      Import (F16, B8, M, E, Fl, Rd, S);
      Check (S.Code = Ok and then Fl = 0, "f16 65504 imports, no flush");
      Export (F16, M, E, Back, Fl, S);
      Check (S.Code = Ok and then Back = B8, "f16 65504 row exact");
      Cases := Cases + 1;

      --  f32 3e38 and its export to f16 / bf16.
      B8 := [16#3F80_0000#, 16#7F61_A5E6#, 0, 16#0000_0001#, 16#8000_0000#,
             16#3F00_0000#, 16#C000_0000#, 16#3E80_0000#];
      Import (F32, B8, M, E, Fl, Rd, S);
      --  Nonzero small values: 1.0, 2**-149, 0.5, -2.0, 0.25 (zeros do not count).
      Check (S.Code = Ok and then Fl = 5, "f32 3e38 imports, five flush");
      Export (F16, M, E, Back, Fl, S);
      Check (S.Code = Too_Large and then S.Index = 1, "f32 3e38 to f16 too large");
      Export (F32, M, E, Back, Fl, S);
      Check (S.Code = Ok and then Back (1) = 16#7F61_A5E6#, "f32 3e38 exact");
      Cases := Cases + 1;

      --  f64: 1e50 fits, 1e60 is out of range, NaN and Inf are errors.
      declare
         B2 : Bits_Array (0 .. 1);
         M2 : Mantissa_Array (0 .. 1);
      begin
         B2 := [16#4A51_1B0E_C57E_649A#, 16#3FF0_0000_0000_0000#];  --  1e50, 1
         Import (F64, B2, M2, E, Fl, Rd, S);
         Check (S.Code = Ok and then E = 153, "f64 1e50 imports at E=153");
         B2 := [16#3FF0_0000_0000_0000#, 16#4C66_9968_D7E5_A2DD#];  --  1, ~1e60
         Import (F64, B2, M2, E, Fl, Rd, S);
         Check (S.Code = Out_Of_Range and then S.Index = 1, "f64 1e60 out of range");
         B2 := [16#3FF0_0000_0000_0000#, 16#7FF8_0000_0000_0000#];
         Import (F64, B2, M2, E, Fl, Rd, S);
         Check (S.Code = Not_A_Number and then S.Index = 1, "f64 NaN error");
         B2 := [16#FFF0_0000_0000_0000#, 0];
         Import (F64, B2, M2, E, Fl, Rd, S);
         Check (S.Code = Infinite and then S.Index = 0, "f64 -Inf error");
         Import_Fixed (F64, [16#3FF0_0000_0000_0000#, 16#40D0_0000_0000_0000#],
                       0, M2, Fl, Rd, S);   --  1 and 16384 at E = 0
         Check (S.Code = Ok and then M2 (1) = Mantissa_Bound, "fixed E fits");
         Import_Fixed (F64, [16#3FF0_0000_0000_0000#, 16#40D0_0004_0000_0000#],
                       0, M2, Fl, Rd, S);   --  16388 at E = 0
         Check (S.Code = Out_Of_Range and then S.Index = 1, "fixed E too big");
      end;
      Cases := Cases + 1;

      --  Low bits lost without flushing: 1 + 2**-23 next to 1024 (f32).
      declare
         B2 : constant Bits_Array (0 .. 1) := [16#4480_0000#, 16#3F80_0001#];
         M2 : Mantissa_Array (0 .. 1);
      begin
         Import (F32, B2, M2, E, Fl, Rd, S);
         Check (S.Code = Ok and then Fl = 0 and then Rd = 1, "rounded count");
      end;
      Cases := Cases + 1;
      Put_Line ("huge activations:" & Natural'Image (Cases) & " cases");
   end Test_Huge;

   ---------------------------------------------------------------------
   procedure Test_Exponents is
      A, B, R : Mantissa_Array (0 .. 3);
      ER : Exponent;
      S  : Status;
      W  : Wide;
      One : Mantissa_Array (0 .. 0);
   begin
      A := [Mantissa_Bound, -Mantissa_Bound, Mantissa_Bound, 1];
      B := A;
      W := Dot (A, 160, B, -160);
      Check (W.Exp = 0 and then W.Mant = 3 * 2 ** 44, "dot exps 160/-160");
      W := Sq_Distance (A, 160, B, -160);
      Check (W.Exp = 320 and then W.Mant = 3 * 2 ** 44, "dist exps 160/-160");

      --  Alignment gaps 30, 31, 32 (half to even).
      One := [Mantissa_Bound];
      for G in 30 .. 32 loop
         W := Sq_Distance (One, 0, One, Exponent (-G));
         declare
            Al   : constant Long_Long_Integer := (if G = 30 then 1 else 0);
            Diff : constant Long_Long_Integer := Bound - Al;
         begin
            Check (W.Mant = Accum (Shift_Right_Even (Diff * Diff, 16)),
                   "gap" & Integer'Image (G));
         end;
      end loop;
      One := [3 * 2 ** 28];
      W := Sq_Distance ([0 => 0], 0, One, -30);   --  0.75 -> 1
      Check (W.Mant = 0, "gap 30, 0.75 rounds to 1 (1*1 >> 16 = 0)");
      W := Dot ([0 => Mantissa_Bound], 0, One, -31);
      Check (W.Exp = -31, "dot keeps the exponent sum");

      --  Add: renormalising edge, no shift at exactly the bound, top exponent.
      Add ([0 => Mantissa_Bound], 0, [0 => 1], 0, R (0 .. 0), ER, S);
      Check (S.Code = Ok and then ER = 1 and then R (0) = 2 ** 29,
             "add shift-down, tie to even");
      Add ([0 => Mantissa_Bound - 1], 0, [0 => 1], 0, R (0 .. 0), ER, S);
      Check (S.Code = Ok and then ER = 0 and then R (0) = Mantissa_Bound,
             "add exactly at the bound");
      Add ([0 => Mantissa_Bound], 160, [0 => Mantissa_Bound], 160,
           R (0 .. 0), ER, S);
      Check (S.Code = Exponent_Overflow, "add at E=160 overflows");
      Add ([0 => 5], 160, [0 => 7], 150, R (0 .. 0), ER, S);
      Check (S.Code = Ok and then ER = 160 and then R (0) = 5,
             "add at E=160 without overflow");
      Scale ([0 => Mantissa_Bound], 0, 2 ** 17, R (0 .. 0), ER, S);
      Check (S.Code = Ok and then ER = 1 and then R (0) = Mantissa_Bound,
             "scale by 2 raises E");
      Scale ([0 => Mantissa_Bound], 160, 2 ** 17, R (0 .. 0), ER, S);
      Check (S.Code = Exponent_Overflow, "scale at E=160 overflows");
      Scale ([0 => 3], 0, 2 ** 15, R (0 .. 0), ER, S);
      Check (S.Code = Ok and then ER = 0 and then R (0) = 2, "scale 1.5 -> 2");

      --  Normalise keeps values.
      declare
         N : Mantissa_Array := [3, -1];
         E : Exponent := 0;
      begin
         Normalise (N, E);
         Check (E = -28 and then N (0) = 3 * 2 ** 28, "normalise");
      end;
      Put_Line ("exponent extremes, gaps 30/31/32, add/scale edges: done");
   end Test_Exponents;

   ---------------------------------------------------------------------
   Big_A, Big_B : Mantissa_Array (0 .. Max_Dim - 1);

   procedure Test_Worst_Case is
      W : Wide;
   begin
      Big_A := [others => Mantissa_Bound];
      Big_B := [others => -Mantissa_Bound];
      W := Dot (Big_A, 0, Big_B, 0);
      Check (W.Mant = -(2 ** 60), "worst-case dot = -2**60");
      W := Sq_Distance (Big_A, 7, Big_B, 7);
      Check (W.Mant = Accum'Last and then W.Exp = 14,
             "worst-case distance = 2**62");
      --  Symmetry and V - V = 0 on random vectors.
      for I in Big_A'Range loop
         Big_A (I) := Rand_Mantissa;
         Big_B (I) := Rand_Mantissa;
      end loop;
      Check (Dot (Big_A, 3, Big_B, -9) = Dot (Big_B, -9, Big_A, 3), "dot symmetric");
      Check (Sq_Distance (Big_A, 3, Big_B, -9) = Sq_Distance (Big_B, -9, Big_A, 3),
             "distance symmetric");
      Check (Sq_Distance (Big_A, 3, Big_A, 3).Mant = 0, "distance to self");
      Put_Line ("worst case dim 65536: done");
   end Test_Worst_Case;

   ---------------------------------------------------------------------
   procedure Test_Messages is
      H     : Header;
      Exps  : constant Exponent_Array (0 .. 2) := [-160, 0, 160];
      Store : Mantissa_Array (0 .. 14);
      Exps2 : Exponent_Array (0 .. 2);
      Store2 : Mantissa_Array (0 .. 14);
      Size  : constant Stream_Element_Count := Message_Size (5, 3);
      Buf   : Stream_Element_Array (0 .. Size - 1);
      Work  : Stream_Element_Array (0 .. Size - 1);
      Last  : Stream_Element_Offset;
      H2    : Header;
      S     : Status;
      Kinds : Natural := 0;

      procedure Reseal (B : in out Stream_Element_Array) is
         C : constant Unsigned_32 := CRC32 (B (0 .. B'Last - 4));
      begin
         for K in 0 .. 3 loop
            B (B'Last - 3 + Stream_Element_Offset (K)) :=
              Stream_Element (Shift_Right (C, 8 * K) and 16#FF#);
         end loop;
      end Reseal;

      procedure Expect (B : Stream_Element_Array; Code : Status_Code;
                        Name : String) is
         HH : Header;
         SS : Status;
      begin
         Read_Header (B, HH, SS);
         if SS.Code = Ok then
            Decode (B, HH, Exps2, Store2, SS);
         end if;
         Check (SS.Code = Code, Name);
         Kinds := Kinds + 1;
      end Expect;

      Digits_9 : constant Stream_Element_Array :=
        [49, 50, 51, 52, 53, 54, 55, 56, 57];   --  "123456789"
   begin
      Check (CRC32 (Digits_9) = 16#CBF4_3926#, "crc32 check value");
      for I in Store'Range loop
         Store (I) := Rand_Mantissa;
      end loop;
      Store (0) := Mantissa_Bound;
      Store (14) := -Mantissa_Bound;
      H.Tag (1 .. 4) := "test";
      H.Layer := 12;
      H.Dim := 5;
      H.Steps := 3;
      Encode (H, Exps, Store, Buf, Last);
      Check (Last = Buf'Last, "encode size");
      Read_Header (Buf, H2, S);
      Check (S.Code = Ok and then H2 = H, "header round trip");
      Decode (Buf, H2, Exps2, Store2, S);
      Check (S.Code = Ok and then Exps2 = Exps and then Store2 = Store,
             "message round trip");

      Work := Buf; Work (50) := Work (50) xor 1;
      Expect (Work, Bad_Checksum, "flipped bit -> checksum");
      Work := Buf; Work (0) := 0;
      Expect (Work, Bad_Magic, "bad magic");
      Work := Buf; Work (4) := 2;
      Expect (Work, Bad_Version, "bad version");
      Work := Buf; Work (6) := 1;
      Expect (Work, Bad_Flags, "bad flags");
      Work := Buf; Work (28 .. 31) := [0, 0, 0, 0];
      Expect (Work, Bad_Size, "dim 0");
      Expect (Buf (0 .. Buf'Last - 1), Bad_Length, "truncated");
      Work := Buf; Work (36) := 200; Work (37) := 0; Reseal (Work);
      Expect (Work, Bad_Exponent, "exponent 200");
      Work := Buf; Work (38 .. 41) := [1, 0, 0, 64]; Reseal (Work);  --  2**30 + 1
      Expect (Work, Bad_Mantissa, "mantissa 2**30 + 1");
      Put_Line ("messages: round trip and" & Natural'Image (Kinds)
                & " corruption kinds");
   end Test_Messages;

begin
   pragma Assert (Version = "0.4");
   Test_Rounding;
   Exhaustive (BF16, "bf16");
   Exhaustive (F16, "f16");
   Test_F32_Sample;
   Test_Huge;
   Test_Exponents;
   Test_Worst_Case;
   Test_Messages;
   Item3_Tests.Run (Checks, Failures);
   Item5_Tests.Run (Checks, Failures);
   Put_Line ("checks:" & Natural'Image (Checks) & ", failures:"
             & Natural'Image (Failures));
   if Failures = 0 then
      Put_Line ("smoke: PASS");
   else
      Put_Line ("smoke: FAIL");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Smoke;
