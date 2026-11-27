with Ada.Streams;          use Ada.Streams;
with Ada.Text_IO;          use Ada.Text_IO;
with Interfaces;           use Interfaces;
with Neuralese;            use Neuralese;
with Neuralese.Book_Files; use Neuralese.Book_Files;
with Neuralese.Bytes;
with Neuralese.Codebook;   use Neuralese.Codebook;
with Neuralese.FSQ;        use Neuralese.FSQ;
with Neuralese.KMeans;     use Neuralese.KMeans;
with Neuralese.Rng;
with Neuralese.Scaled;     use Neuralese.Scaled;

package body Item3_Tests is

   Count_Checks, Count_Failures : Natural := 0;

   procedure Check (Cond : Boolean; Name : String) is
   begin
      Count_Checks := Count_Checks + 1;
      if not Cond then
         Count_Failures := Count_Failures + 1;
         Put_Line ("FAIL: " & Name);
      end if;
   end Check;

   State : Unsigned_64 := 16#C0DE_B00C#;
   function Rand (Lo, Hi : Long_Long_Integer) return Long_Long_Integer is
      V : Unsigned_64;
   begin
      Neuralese.Rng.Next (State, V);
      return Lo + Long_Long_Integer (V mod Unsigned_64 (Hi - Lo + 1));
   end Rand;

   ---------------------------------------------------------------------
   procedure Test_Helpers is
      M  : Mantissa_Array := [5, 4, -5, 7, 0, 2 ** 30];
      Ch : Natural;
      S9 : constant Stream_Element_Array := [49, 50, 51, 52, 53, 54, 55, 56, 57];
      V  : Unsigned_64;
      St : Unsigned_64 := 0;
   begin
      Check (Div_Round_Even (5, 2) = 2, "5/2 -> 2");
      Check (Div_Round_Even (7, 2) = 4, "7/2 -> 4");
      Check (Div_Round_Even (-5, 2) = -2, "-5/2 -> -2");
      Check (Div_Round_Even (-7, 2) = -4, "-7/2 -> -4");
      Check (Div_Round_Even (10, 4) = 2, "10/4 -> 2");
      Check (Div_Round_Even (14, 4) = 4, "14/4 -> 4");
      Check (Div_Round_Even (1, 3) = 0, "1/3 -> 0");
      Check (Div_Round_Even (2, 3) = 1, "2/3 -> 1");
      Check (Div_Round_Even (-2, 3) = -1, "-2/3 -> -1");
      Rescale (M, 0, 1, Ch);
      Check (M = [2, 2, -2, 4, 0, 2 ** 29] and then Ch = 3, "rescale by 1");
      Rescale (M, 3, 3, Ch);
      Check (Ch = 0, "rescale by 0");
      Check (Neuralese.Bytes.CRC32 (S9) = 16#CBF4_3926#, "crc32 check value");
      --  SplitMix64 reference value for seed 0 (first output).
      Neuralese.Rng.Next (St, V);
      Check (V = 16#E220_A839_7B1D_CDAF#, "splitmix64 first value");
      Put_Line ("item3 helpers: done");
   end Test_Helpers;

   ---------------------------------------------------------------------
   procedure Test_VQ is
      --  4 codes of dim 2 at Ec = 0 (realistic magnitudes: distances are
      --  Sq_Distance values, each squared term shifted right by Frac_Bits).
      Codes : constant Mantissa_Array :=
        [2 ** 20, 2 ** 20,   -(2 ** 20), -(2 ** 20),   2 ** 20, 2 ** 20,
         0, 3 * 2 ** 20];
      Big   : Mantissa_Array (0 .. 37 * 16 - 1);
      Qr    : Mantissa_Array (0 .. 15);
      Sym   : Symbol;
      Syms  : Symbol_Array (0 .. 3);
      Store : Mantissa_Array (0 .. 7);
      Exps  : Exponent_Array (0 .. 3);
      Cnt   : Count_Array (0 .. 3);
      S     : Status;
      Good  : Natural := 0;
   begin
      --  Tie between codes 0 and 2 (identical) -> lowest index.
      Check (Nearest (Codes, 2, 0, [2 ** 20, 2 ** 20], 0) = 0,
             "identical codes tie");
      --  Equidistant codes 0 and 1 from the origin -> 0.
      Check (Nearest (Codes, 2, 0, [0, 0], 0) = 0, "equidistant tie");
      --  Same value at another exponent: 3 * 2**20 at E=0 == 3 * 2**10
      --  at E=10.
      Check (Nearest (Codes, 2, 0, [0, 3 * 2 ** 10], 10) = 3,
             "cross-exponent match");
      Check (Code_Dist (Codes, 2, 0, 3, [0, 3 * 2 ** 10], 10).Mant = 0,
             "cross-exponent distance 0");
      --  Differences below the Sq_Distance resolution (squared term under
      --  2**15 after alignment) round to 0 and tie: lowest index wins.
      Check (Nearest ([10, 10, 0, 3], 2, 0, [0, 3], 0) = 0,
             "sub-resolution distances tie to the lowest index");
      --  Codes at E=150, query at E=-150 (about 0): smallest norm wins.
      Check (Nearest ([2 ** 30, 0, 5, 5, -7, 1], 2, 150, [2 ** 30, 2 ** 30],
                      -150) = 1, "huge codebook, tiny query");
      Check (Nearest ([2 ** 30, 0, 5, 5], 2, -150, [3, 0], 150) = 0,
             "tiny codebook, huge query");

      --  Random: Post of Nearest checks optimality on every call.
      for I in Big'Range loop
         Big (I) := Mantissa (Rand (-(2 ** 30), 2 ** 30));
      end loop;
      for T in 1 .. 300 loop
         for I in Qr'Range loop
            Qr (I) := Mantissa (Rand (-(2 ** 30), 2 ** 30));
         end loop;
         Sym := Nearest (Big, 16, Exponent (Rand (-3, 3)), Qr,
                         Exponent (Rand (-3, 3)));
         Good := Good + (if Natural (Sym) < 37 then 1 else 0);
      end loop;
      Check (Good = 300, "300 random nearest searches (Post checked)");

      --  Each code row encodes to itself (or an identical earlier code).
      Encode (Codes, 2, 0, Codes, [0, 0, 0, 0], Syms);
      Check (Syms = [0, 1, 0, 3], "codes encode to themselves");
      Decode (Codes, 2, 0, [3, 1, 0, 2], Store, Exps, S);
      Check (S.Code = Ok and then Store = [0, 3 * 2 ** 20,
             -(2 ** 20), -(2 ** 20), 2 ** 20, 2 ** 20, 2 ** 20, 2 ** 20]
             and then Exps = [0, 0, 0, 0], "decode");
      Decode (Codes, 2, 0, [0, 1, 4, 2], Store, Exps, S);
      Check (S.Code = Bad_Symbol and then S.Index = 2, "decode symbol 4/4");
      Usage ([3, 3, 0, 3], 4, Cnt);
      Check (Cnt = [1, 0, 0, 3], "usage counts");

      --  Worst case: dim 65536 at the mantissa bound, K = 2.
      declare
         W  : Mantissa_Array (0 .. 2 * Max_Dim - 1);
         Qw : Mantissa_Array (0 .. Max_Dim - 1) := [others => -(2 ** 30)];
         D  : Wide;
      begin
         W (0 .. Max_Dim - 1) := [others => 2 ** 30];
         W (Max_Dim .. W'Last) := [others => -(2 ** 30)];
         Check (Nearest (W, Max_Dim, 0, Qw, 0) = 1, "dim 65536 worst case");
         D := Code_Dist (W, Max_Dim, 0, 0, Qw, 0);
         Check (D.Mant = 2 ** 62, "dim 65536 distance 2**62 fits");
         Qw (0) := 0;
         Check (Nearest (W, Max_Dim, 0, Qw, 0) = 1, "dim 65536 near tie");
      end;
      Put_Line ("vq: done");
   end Test_VQ;

   ---------------------------------------------------------------------
   procedure Test_FSQ is
      One  : constant Mantissa := 2 ** 16;     --  1.0 at E = 0
      Idx  : Level_Array (0 .. 6);
      Sn   : Natural;
      S    : Status;
      L3   : constant Level_Count_Array (0 .. 6) := [others => 3];
      L4   : constant Level_Count_Array (0 .. 6) := [others => 4];
      Vals : constant Mantissa_Array :=
        [-One, -One / 2, 0, One / 2, One, One + 1, -2 * One];
      Trips, Bad : Natural := 0;
      M1   : Mantissa_Array (0 .. 0);
      E1   : Exponent;
      I1   : Level_Array (0 .. 0);
      Rm   : Mantissa;
      Er   : Exponent;
   begin
      Quantize (Vals, 0, L3, One, 0, False, Idx, Sn, S);
      Check (S.Code = Ok and then Idx = [0, 0, 1, 2, 2, 2, 0],
             "L=3: ends, ties to even, snaps");
      Check (Sn = 2, "L=3: two snapped");
      Quantize (Vals, 0, L3, One, 0, True, Idx, Sn, S);
      Check (S.Code = Saturated and then S.Index = 5, "strict -> Saturated");
      Quantize ([0, One / 3, -One / 3, One - 1, 1, -1, One / 2],
                0, L4, One, 0, False, Idx, Sn, S);
      --  L=4 levels -1, -1/3, 1/3, 1; boundaries -2/3, 0, 2/3.
      Check (S.Code = Ok and then Idx = [2, 2, 1, 3, 2, 1, 2] and then Sn = 0,
             "L=4 levels and the 0 tie");
      --  Cross exponent: huge values saturate, tiny ones sit mid-range.
      Quantize ([1, -1, 1, -1, 0, 0, 0], 100, L3, One, 0, False, Idx, Sn, S);
      Check (Idx = [2, 0, 2, 0, 1, 1, 1] and then Sn = 4, "huge values snap");
      Quantize ([1, -1, 0, 1, 1, 1, 1], -150, L4, One, 0, False,
                Idx, Sn, S);
      Check (Idx (0 .. 2) = [2, 1, 2] and then Sn = 0,
             "tiny values: sign picks the side, 0 ties to even");

      --  Every level of every L in 2 .. 256 decodes and re-encodes to
      --  itself, for three ranges.
      for R_Case in 1 .. 3 loop
         Rm := (case R_Case is when 1 => One, when 2 => 242_483,
                               when others => 3);
         Er := (case R_Case is when 1 => 0, when 2 => 7, when others => -40);
         for L in Level_Count loop
            for J in 0 .. L - 1 loop
               Dequantize ([0 => Level_Index (J)], [0 => L], Rm, Er, M1, E1);
               Quantize (M1, E1, [0 => L], Rm, Er, True, I1, Sn, S);
               Trips := Trips + 1;
               if S.Code /= Ok or else Natural (I1 (0)) /= J then
                  Bad := Bad + 1;
               end if;
            end loop;
         end loop;
      end loop;
      Check (Bad = 0, "level round trips:" & Natural'Image (Trips));

      Check (Pack ([7, 4, 4, 4], [8, 5, 5, 5]) = 999, "pack top = 999");
      Check (Pack ([1, 2, 0, 0], [8, 5, 5, 5]) = 17, "pack 1 + 2*8");
      Check (Product ([8, 5, 5, 5]) = 1000, "product 1000");
      declare
         Many : constant Level_Count_Array (0 .. 8191) := [others => 256];
         V    : Mantissa_Array (0 .. 8191);
         Ix   : Level_Array (0 .. 8191);
      begin
         Check (Product (Many) = 2 ** 62 + 1, "product saturates for 8192 dims");
         for I in V'Range loop
            V (I) := Mantissa (Rand (-(2 ** 30), 2 ** 30));
         end loop;
         Quantize (V, 3, Many, 2 ** 30, 3, True, Ix, Sn, S);
         Check (S.Code = Ok and then Sn = 0, "8192 dims, 256 levels");
      end;
      Put_Line ("fsq:" & Natural'Image (Trips) & " level round trips");
   end Test_FSQ;

   ---------------------------------------------------------------------
   procedure Test_KMeans is
      N   : constant := 200;
      Dim : constant := 4;
      Data : Mantissa_Array (0 .. N * Dim - 1);
      C1, C2 : Mantissa_Array (0 .. 4 * Dim - 1);
      A1, A2 : Symbol_Array (0 .. N - 1);
      Perm : Count_Array (0 .. N - 1);
      Cnt  : Count_Array (0 .. 3);
      Sums : Sum_Array (0 .. Dim - 1);
      R1, R2 : Result;
      Centre : constant array (0 .. 3) of Long_Long_Integer :=
        [-300_000, -100_000, 100_000, 300_000];
      Ok_Assign, Ok_Mean : Boolean := True;
      Sum  : Long_Long_Integer;
      K_N  : Count_Array (0 .. 4);
      CN   : Mantissa_Array (0 .. 5 * Dim - 1);
      AN   : Symbol_Array (0 .. 4);
      Cn5  : Count_Array (0 .. 4);
   begin
      for Row in 0 .. N - 1 loop
         for D in 0 .. Dim - 1 loop
            Data (Row * Dim + D) :=
              Mantissa (Centre (Row mod 4) + Rand (-1000, 1000));
         end loop;
      end loop;
      Train (Data, Dim, 0, 4, 50, 42, C1, A1, Perm, Cnt, Sums, R1);
      Train (Data, Dim, 0, 4, 50, 42, C2, A2, Perm, Cnt, Sums, R2);
      Check (C1 = C2 and then A1 = A2 and then R1 = R2, "same seed, same book");
      Check (R1.Changed = 0 and then R1.Iterations < 50, "converged");
      --  At convergence: every row sits at its nearest code, and every
      --  used code is the rounded mean of its rows.
      for Row in 0 .. N - 1 loop
         if Nearest (C1, Dim, 0, Data (Row * Dim .. Row * Dim + Dim - 1), 0)
           /= A1 (Row)
         then
            Ok_Assign := False;
         end if;
      end loop;
      Check (Ok_Assign, "rows at their nearest code");
      for C in 0 .. 3 loop
         for D in 0 .. Dim - 1 loop
            Sum := 0;
            Cnt (C) := 0;
            for Row in 0 .. N - 1 loop
               if Natural (A1 (Row)) = C then
                  Sum := Sum + Long_Long_Integer (Data (Row * Dim + D));
                  Cnt (C) := Cnt (C) + 1;
               end if;
            end loop;
            if Cnt (C) > 0 and then Long_Long_Integer (C1 (C * Dim + D))
                                    /= Div_Round_Even (Sum, Cnt (C))
            then
               Ok_Mean := False;
            end if;
         end loop;
      end loop;
      Check (Ok_Mean, "codes are rounded means");
      Check (Max_Abs (C1) <= Max_Abs (Data), "means stay in range");
      Train (Data, Dim, 0, 4, 50, 43, C2, A2, Perm, Cnt, Sums, R2);
      Check (R2.Iterations >= 1, "another seed runs");
      --  K = N: every row becomes its own code.
      Train (Data (0 .. 5 * Dim - 1), Dim, 0, 5, 3, 7, CN, AN,
             Perm (0 .. 4), Cn5, Sums, R1);
      for C in 0 .. 4 loop
         K_N (C) := 0;
      end loop;
      for Row in 0 .. 4 loop
         K_N (Natural (AN (Row))) := K_N (Natural (AN (Row))) + 1;
      end loop;
      Check (K_N = [1, 1, 1, 1, 1] and then R1.Empty = 0, "K = N");
      Put_Line ("kmeans: done");
   end Test_KMeans;

   ---------------------------------------------------------------------
   procedure Reseal (B : in out Stream_Element_Array) is
      C : constant Unsigned_32 := Neuralese.Bytes.CRC32 (B (B'First .. B'Last - 4));
   begin
      Neuralese.Bytes.Put_U32 (B, B'Last - 3, C);
   end Reseal;

   procedure Test_Files is
      H     : constant Book_Info :=
        (Tag => "test-book" & [1 .. 7 => Character'Val (0)],
         K => 3, Dim => 2, Ec => -7);
      Codes : constant Mantissa_Array := [1, -2, 2 ** 30, -(2 ** 30), 0, 5];
      Buf   : Stream_Element_Array (0 .. Book_Size (3, 2) - 1);
      Work  : Stream_Element_Array (Buf'Range);
      Last  : Stream_Element_Offset;
      H2    : Book_Info;
      C2    : Mantissa_Array (0 .. 5);
      S     : Status;

      procedure Expect_Book (B : Stream_Element_Array; Code : Status_Code;
                             Name : String) is
         Hb : Book_Info;
         Cb : Mantissa_Array (0 .. 5);
         Sb : Status;
      begin
         Read_Book_Header (B, Hb, Sb);
         if Sb.Code = Ok then
            Decode_Book (B, Hb, Cb, Sb);
         end if;
         Check (Sb.Code = Code, Name & " (got " & Status_Code'Image (Sb.Code)
                & ")");
      end Expect_Book;

      HV : constant Sym_Info := (Kind => VQ, Steps => 4, Dim => 2,
                                 Book_Id => 16#DEAD_BEEF#, K => 3,
                                 Rm => 0, Er => 0);
      HF : constant Sym_Info := (Kind => Neuralese.Book_Files.FSQ, Steps => 2, Dim => 3,
                                 Book_Id => 0, K => 0,
                                 Rm => 2 ** 16, Er => 1);
      BV : Stream_Element_Array (0 .. Sym_Size (HV) - 1);
      BF : Stream_Element_Array (0 .. Sym_Size (HF) - 1);
      WV : Stream_Element_Array (BV'Range);
      WF : Stream_Element_Array (BF'Range);
      Hs : Sym_Info;
      Sy : Symbol_Array (0 .. 3);
      Lv : Level_Count_Array (0 .. 2);
      Ix : Level_Array (0 .. 5);
   begin
      Encode_Book (H, Codes, Buf, Last);
      Check (Last = Buf'Last, "nlcb size");
      Read_Book_Header (Buf, H2, S);
      Check (S.Code = Ok and then H2 = H, "nlcb header round trip");
      Decode_Book (Buf, H2, C2, S);
      Check (S.Code = Ok and then C2 = Codes, "nlcb round trip");
      Check (Trailer (Buf) = Neuralese.Bytes.CRC32 (Buf (0 .. Buf'Last - 4)),
             "codebook id is the trailer");
      Work := Buf; Work (40) := Work (40) xor 4;
      Expect_Book (Work, Bad_Checksum, "nlcb flipped bit");
      Work := Buf; Work (1) := 0;
      Expect_Book (Work, Bad_Magic, "nlcb magic");
      Work := Buf; Work (4) := 9;
      Expect_Book (Work, Bad_Version, "nlcb version");
      Work := Buf; Work (34) := 1;
      Expect_Book (Work, Bad_Flags, "nlcb reserved");
      Work := Buf; Work (24 .. 27) := [0, 0, 0, 0];
      Expect_Book (Work, Bad_Size, "nlcb K = 0");
      Work := Buf; Work (32 .. 33) := [200, 0];
      Expect_Book (Work, Bad_Exponent, "nlcb exponent 200");
      Expect_Book (Buf (0 .. Buf'Last - 1), Bad_Length, "nlcb truncated");
      Work := Buf; Work (36 .. 39) := [1, 0, 0, 64]; Reseal (Work);
      Expect_Book (Work, Bad_Mantissa, "nlcb mantissa 2**30 + 1");

      Encode_VQ (HV, [0, 2, 1, 2], BV, Last);
      Read_Sym_Header (BV, Hs, S);
      Check (S.Code = Ok and then Hs = HV, "nlsy vq header");
      Decode_VQ (BV, Hs, Sy, S);
      Check (S.Code = Ok and then Sy = [0, 2, 1, 2], "nlsy vq round trip");
      WV := BV; WV (34) := 3; Reseal (WV);
      Decode_VQ (WV, Hs, Sy, S);
      Check (S.Code = Bad_Symbol and then S.Index = 1, "nlsy symbol 3 of 3");
      WV := BV; WV (33) := 1;
      Decode_VQ (WV, Hs, Sy, S);
      Check (S.Code = Bad_Checksum, "nlsy vq checksum");
      WV := BV; WV (6) := 3;
      Read_Sym_Header (WV, Hs, S);
      Check (S.Code = Bad_Kind, "nlsy kind 3");
      WV := BV; WV (20 .. 23) := [0, 0, 0, 0];
      Read_Sym_Header (WV, Hs, S);
      Check (S.Code = Bad_Size, "nlsy vq K = 0");

      Encode_FSQ (HF, [8, 5, 256], [7, 4, 255, 0, 0, 0], BF, Last);
      Read_Sym_Header (BF, Hs, S);
      Check (S.Code = Ok and then Hs = HF, "nlsy fsq header");
      Decode_FSQ (BF, Hs, Lv, Ix, S);
      Check (S.Code = Ok and then Lv = [8, 5, 256]
             and then Ix = [7, 4, 255, 0, 0, 0], "nlsy fsq round trip");
      WF := BF; WF (33) := 0; Reseal (WF);
      Decode_FSQ (WF, Hs, Lv, Ix, S);
      Check (S.Code = Bad_Range and then S.Index = 1, "nlsy fsq level 1");
      WF := BF; WF (36) := 5; Reseal (WF);
      Decode_FSQ (WF, Hs, Lv, Ix, S);
      Check (S.Code = Bad_Symbol and then S.Index = 1, "nlsy fsq index 5 of 5");
      WF := BF; WF (28 .. 31) := [0, 0, 0, 0]; Reseal (WF);
      Read_Sym_Header (WF, Hs, S);
      Check (S.Code = Bad_Range, "nlsy fsq range 0");
      Put_Line ("nlcb / nlsy: round trips and corruption kinds");
   end Test_Files;

   procedure Run (Checks, Failures : in out Natural) is
   begin
      Test_Helpers;
      Test_VQ;
      Test_FSQ;
      Test_KMeans;
      Test_Files;
      Checks := Checks + Count_Checks;
      Failures := Failures + Count_Failures;
   end Run;

end Item3_Tests;
