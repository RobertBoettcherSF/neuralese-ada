with Ada.Streams;            use Ada.Streams;
with Ada.Text_IO;            use Ada.Text_IO;
with Interfaces;             use Interfaces;
with Neuralese;              use Neuralese;
with Neuralese.Bytes;
with Neuralese.Codebook;     use Neuralese.Codebook;
with Neuralese.KMeans;       use Neuralese.KMeans;
with Neuralese.Matrix_Files; use Neuralese.Matrix_Files;
with Neuralese.Probes;       use Neuralese.Probes;
with Neuralese.Rows;         use Neuralese.Rows;
with Neuralese.Scaled;       use Neuralese.Scaled;
with Neuralese.Vectors;      use Neuralese.Vectors;

package body Item5_Tests is

   Count_Checks, Count_Failures : Natural := 0;

   procedure Check (Cond : Boolean; Name : String) is
   begin
      Count_Checks := Count_Checks + 1;
      if not Cond then
         Count_Failures := Count_Failures + 1;
         Put_Line ("FAIL: " & Name);
      end if;
   end Check;

   function W (M : Long_Long_Integer; E : Integer) return Wide is
     ((Mant => Accum (M), Exp => Wide_Exponent (E)));

   --  M * 2 ** (E - 16) = N exactly.
   function Value_Is (M : Mantissa; E : Exponent; N : Long_Long_Integer)
     return Boolean
   is (if E >= 16 then Long_Long_Integer (M) * 2 ** (Integer (E) - 16) = N
       else N * 2 ** (16 - Integer (E)) = Long_Long_Integer (M));

   ---------------------------------------------------------------------
   procedure Test_Top is
      T    : Hit_Array (0 .. 2);
      Fill : Natural := 0;
      --  Scores 5, 7, 7, 3, 7 (as Wide values with mixed exponents).
      Sc   : constant array (0 .. 4) of Wide :=
        [W (5, 0), W (14, -1), W (7, 0), W (3, 0), W (28, -2)];
      U    : Hit_Array (5 .. 6);
      UF   : Natural := 0;
   begin
      for R in Sc'Range loop
         Offer (T, Fill, R, Sc (R));
      end loop;
      Check (Fill = 3, "top3 filled");
      Check (T (0).Row = 1 and then T (1).Row = 2 and then T (2).Row = 4,
             "ties keep the lowest rows, best first");
      Check (Sorted (T, Fill), "top3 sorted");
      --  A later equal score never displaces an earlier row.
      Offer (T, Fill, 9, W (7, 0));
      Check (T (2).Row = 4, "equal late row does not enter");
      Offer (T, Fill, 10, W (8, 0));
      Check (T (0).Row = 10 and then T (3 - 1).Row = 2, "better row enters");
      --  Any first index works.
      Offer (U, UF, 0, W (-1, 0));
      Offer (U, UF, 1, W (-1, 0));
      Offer (U, UF, 2, W (-1, 0));
      Check (UF = 2 and then U (5).Row = 0 and then U (6).Row = 1,
             "negative ties, slice from 5");
      Check (Better ((Row => 0, Score => W (1, 0)), (Row => 1, Score => W (1, 0)))
             and then not Better ((Row => 1, Score => W (1, 0)),
                                  (Row => 0, Score => W (1, 0))),
             "better: equal score, lower row");
      Put_Line ("rows: top-k ties and order");
   end Test_Top;

   procedure Test_Add_Pack is
      M  : Mantissa_Array (0 .. 3);
      E  : Exponent;
      S  : Status;
      WW : Wide_Array (0 .. 3);
      Big : constant Mantissa_Array (0 .. Max_Dim - 1) :=
        [others => Mantissa_Bound];
      Wd  : Wide;
   begin
      Check (Add_Wide (W (3, 0), W (5, 0)) = W (8, 0), "add same exp");
      Check (Add_Wide (W (1, 2), W (6, 0)) = W (3, 2), "add 1*4 + 6 -> 2.5 -> 2+1");
      Check (Add_Wide (W (1, 2), W (2, 0)) = W (1, 2),
             "add: the aligned operand 0.5 rounds to even 0");
      Check (Add_Wide (W (1, 0), W (1, 2)) = W (1, 2), "add 0.25 + 1 -> 1 (0.25 rounds away)");
      Check (Add_Wide (W (2 ** 61, 0), W (2 ** 61, 0)) = W (2 ** 62, 0), "add at the bound");
      --  Pack: exact values, smallest exponent.
      WW := [W (2 ** 30, 0), W (-3, 0), W (0, 5), W (1, -40)];
      Pack (WW, M, E, S);
      Check (S.Code = Ok and then E = 0 and then M (0) = 2 ** 30 and then M (1) = -3
             and then M (2) = 0 and then M (3) = 0, "pack at exponent 0");
      WW := [W (2 ** 31, 0), W (3, 0), W (1, 0), W (-2 ** 31 - 2, 0)];
      Pack (WW, M, E, S);
      --  -(2**31 + 2) needs two shifts: 2**29 + 0.5 rounds to even 2**29.
      Check (S.Code = Ok and then E = 2 and then M (0) = 2 ** 29 and then M (1) = 1
             and then M (2) = 0 and then M (3) = -2 ** 29, "pack shifts, half even");
      WW := [W (1, 0), W (-1, 0), W (0, 0), W (1, 0)];
      Pack (WW, M, E, S);
      Check (S.Code = Ok and then E = -30 and then M (0) = 2 ** 30, "pack left shift");
      WW := [others => W (0, 0)];
      Pack (WW, M, E, S);
      Check (S.Code = Ok and then E = Exponent'First and then M = [0, 0, 0, 0], "pack zeros");
      WW := [W (2 ** 62, 320), W (1, 0), W (0, 0), W (0, 0)];
      Pack (WW, M, E, S);
      Check (S.Code = Exponent_Overflow and then S.Index = 0, "pack overflow");
      WW := [W (2 ** 31 - 1, 0), W (0, 0), W (0, 0), W (0, 0)];
      Pack (WW, M, E, S);
      Check (S.Code = Ok and then E = 1 and then M (0) = 2 ** 30, "pack rounds up to the bound");
      --  Mul_Pack: (2 * 3) and (0.5 * -4) at exponent 0.
      Mul_Pack ([2 * 2 ** 16, 2 ** 15], 0, [3 * 2 ** 16, -4 * 2 ** 16], 0,
                WW (0 .. 1), M (0 .. 1), E, S);
      Check (S.Code = Ok and then Value_Is (M (0), E, 6)
             and then Value_Is (M (1), E, -2), "mul_pack");
      --  Worst case: dim 65,536, every mantissa at the bound.
      Wd := Dot (Big, 0, Big, 0);
      Check (Wd.Mant = 2 ** 60, "worst dot 2**60");
      Wd := Add_Wide (Add_Wide (Wd, As_Wide (Mantissa_Bound, 0)),
                      As_Wide (Mantissa_Bound, 0));
      Check (Wd.Mant = 2 ** 60 + 2 ** 31, "worst dot plus two biases");
      Put_Line ("rows: add_wide, pack, mul_pack, worst case dim 65536");
   end Test_Add_Pack;

   ---------------------------------------------------------------------
   procedure Test_Files is
      H  : constant Mx_Info :=
        (Kind => Probe, Tag => "test-probe" & [1 .. 6 => Character'Val (0)],
         Rows => 2, Cols => 3, Has_Bias => True, Has_Pre => False,
         Trainer => Hinge_SVM, Seed => 16#1_0000_0005#, Names_Bytes => 4);
      HB : Stream_Element_Array (0 .. Header_Bytes - 1);
      G  : Mx_Info;
      S  : Status;
      VB : Stream_Element_Array (0 .. 13);
      M  : Mantissa_Array (0 .. 2);
      E  : Exponent;
      C1, C2 : Unsigned_32;
      Txt : constant Stream_Element_Array (0 .. 8) := [1, 2, 3, 4, 5, 6, 7, 8, 9];
   begin
      Encode_Header (H, HB);
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Ok and then G = H, "nlmx header round trip");
      Check (File_Size (H) = 52 + 10 + 4 + 2 * 14 + 4, "nlmx size");
      Read_Header (HB, File_Size (H) + 1, G, S);
      Check (S.Code = Bad_Length, "nlmx length");
      HB (0) := Character'Pos ('X');
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Bad_Magic and then S.Index = 0, "nlmx magic");
      Encode_Header (H, HB);
      HB (6) := 9;
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Bad_Kind, "nlmx kind");
      Encode_Header (H, HB);
      HB (32) := 4;
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Bad_Flags, "nlmx flags");
      Encode_Header (H, HB);
      HB (34) := 3;
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Bad_Flags and then S.Index = 34, "nlmx trainer");
      Encode_Header (H, HB);
      HB (4) := 2;
      Read_Header (HB, File_Size (H), G, S);
      Check (S.Code = Bad_Version, "nlmx version");
      Encode_Header ((H with delta Kind => Translator, Rows => 3, Names_Bytes => 0,
                      Trainer => Imported), HB);
      HB (24) := 2;
      Read_Header (HB, File_Size ((H with delta Kind => Translator, Names_Bytes => 0,
                                   Trainer => Imported)), G, S);
      Check (S.Code = Bad_Size, "nlmx translator must be square");
      Encode_Vec ([5, -2 ** 30, 2 ** 30], -7, VB);
      Decode_Vec (VB, M, E, S);
      Check (S.Code = Ok and then E = -7 and then M = [5, -2 ** 30, 2 ** 30],
             "nlmx vector round trip");
      VB (2 + 4 + 3) := 16#40#;  --  element 1: -2**30 becomes 2**30 ...
      VB (2 + 4) := 1;           --  ... and then 2**30 + 1
      Decode_Vec (VB, M, E, S);
      Check (S.Code = Bad_Mantissa and then S.Index = 1, "nlmx bad mantissa");
      Neuralese.Bytes.Put_U16 (VB, 0, 200);
      Decode_Vec (VB, M, E, S);
      Check (S.Code = Bad_Exponent and then S.Index = 0, "nlmx bad exponent");
      --  CRC in pieces equals the whole CRC.
      C1 := Neuralese.Bytes.CRC32 (Txt);
      C2 := Neuralese.Bytes.CRC32_Final
        (Neuralese.Bytes.CRC32_Update
           (Neuralese.Bytes.CRC32_Update (Neuralese.Bytes.CRC32_Start, Txt (0 .. 3)),
            Txt (4 .. 8)));
      Check (C1 = C2 and then C1 = 16#40EF_AB9E#, "crc32 in pieces (zlib value)");
      Put_Line ("nlmx: round trips, 8 corruption kinds, crc in pieces");
   end Test_Files;

   ---------------------------------------------------------------------
   procedure Test_Probes is
      --  Six rows of dim 2, three classes, clearly apart. Mantissas are
      --  scaled by 2**20, as imported data uses the top bits.
      U    : constant := 2 ** 20;
      Data : constant Mantissa_Array :=
        [100 * U, 0, 90 * U, 10 * U,   0, 100 * U, 10 * U, 90 * U,
         -100 * U, -100 * U, -90 * U, -110 * U];
      Lab  : constant Class_Array := [0, 0, 1, 1, 2, 2];
      All_Rows : constant Index_Array := [0, 1, 2, 3, 4, 5];
      Wt   : Mantissa_Array (0 .. 5);
      Ew   : Exponent_Array (0 .. 2);
      Bi   : Mantissa_Array (0 .. 2);
      Eb   : Exponent;
      Cnt  : Count_Array (0 .. 2);
      Sums : Sum_Array (0 .. 5);
      BW   : Wide_Array (0 .. 2);
      S    : Status;
      Correct : Natural;
      Conf : Count_Array (0 .. 8);
      Work : Mantissa_Array (0 .. 8);
      Ord  : Index_Array (0 .. 5);
      Xa, Ng, Tp : Mantissa_Array (0 .. 2);
      Upd  : Natural;
      P1, P2 : Index_Array (0 .. 9) := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
      St1, St2 : Unsigned_64 := 42;
      Same : Boolean;
   begin
      Train_Mean (Data, 2, 0, Lab, All_Rows, 3, Wt, Ew, Bi, Eb, Cnt, Sums, BW, S);
      Check (S.Code = Ok and then Wt = [95 * U, 5 * U, 5 * U, 95 * U, -95 * U, -105 * U], "class means half even");
      Evaluate (Wt, 2, Ew, Bi, Eb, Data, 0, Lab, All_Rows, Correct, Conf);
      Check (Correct = 6 and then Conf (0) = 2 and then Conf (4) = 2, "mean probe fits");
      Check (Classify (Wt, 2, Ew, Bi, Eb, [200 * U, 0], 0) = 0, "classify");
      Train_Mean (Data, 2, 0, Lab, [0, 1, 2, 3], 3, Wt, Ew, Bi, Eb, Cnt, Sums, BW, S);
      Check (S.Code = Empty_Class and then S.Index = 2, "empty class is an error");
      Train_SVM (Data, 2, 0, Lab, All_Rows, 3, 5, 8, 7, Wt, Ew, Bi, Eb, Work,
                 Ord, Xa, Ng, Tp, BW, Upd, S);
      Check (S.Code = Ok and then Upd > 0, "svm trains");
      Evaluate (Wt, 2, Ew, Bi, Eb, Data, 0, Lab, All_Rows, Correct, Conf);
      Check (Correct = 6, "svm fits separable data");
      --  Ties: two identical classes, the lower one wins.
      Check (Classify ([1, 1, 1, 1], 2, [0, 0], [0, 0], 0, [5, 5], 0) = 0,
             "classify ties go to the lowest class");
      Shuffle (P1, St1);
      Shuffle (P2, St2);
      Check (P1 = P2, "shuffle is seeded");
      St2 := 43;
      P2 := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
      Shuffle (P2, St2);
      Same := P1 = P2;
      Check (not Same, "another seed, another order");
      Put_Line ("probes: mean, svm, classify ties, seeded shuffle");
   end Test_Probes;

   procedure Run (Checks, Failures : in out Natural) is
   begin
      Test_Top;
      Test_Add_Pack;
      Test_Files;
      Test_Probes;
      Checks := Checks + Count_Checks;
      Failures := Failures + Count_Failures;
   end Run;

end Item5_Tests;
