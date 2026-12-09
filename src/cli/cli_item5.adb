with Ada.Calendar;               use Ada.Calendar;
with Ada.Command_Line;           use Ada.Command_Line;
with Ada.Long_Float_Text_IO;
with Ada.Strings.Fixed;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Streams;                use Ada.Streams;
with Ada.Strings.Unbounded;      use Ada.Strings.Unbounded;
with Ada.Text_IO;                use Ada.Text_IO;
with Interfaces;                 use Interfaces;
with Cli_Buffers;
with Cli_Common;                 use Cli_Common;
with Item5_Buffers;              use Item5_Buffers;
with Neuralese;                  use Neuralese;
with Neuralese.Bytes;
with Neuralese.Codebook;         use Neuralese.Codebook;
with Neuralese.Floats;           use Neuralese.Floats;
with Neuralese.Matrix_Files;     use Neuralese.Matrix_Files;
with Neuralese.Messages;
with Neuralese.Probes;           use Neuralese.Probes;
with Neuralese.Rows;             use Neuralese.Rows;
with Neuralese.Scaled;           use Neuralese.Scaled;
with Neuralese.Vectors;          use Neuralese.Vectors;
with Npy;

package body Cli_Item5 is

   package CB  renames Cli_Buffers;
   --  Weight rows (probe classes, translator rows) share the CLI's
   --  second store; the two are never used by one command at once.
   Weights : Mantissa_Array renames CB.Store_B;
   package Msg renames Neuralese.Messages;
   use type SIO.Count;
   subtype SEO is Ada.Streams.Stream_Element_Offset;

   ---------------------------------------------------------------------
   --  Options
   Pos       : array (1 .. 8) of Unbounded_String;
   Pos_N     : Natural := 0;
   Out_Path, Unembed, Vocab_Path, Gain_Path, Trans_Path, Target_Path,
   Steps_Opt, Dtype_Opt, Bias_Path, Pre_Path, Names_Path, Probe_Kind,
   Tag_Opt, Bias_Out : Unbounded_String;
   K_Opt     : Integer := 10;
   Dim_Opt   : Integer := 0;
   Seed      : Unsigned_64 := 1;
   Split     : Integer := 80;
   Epochs    : Integer := 5;
   Decay     : Integer := 8;
   Controls  : Integer := 5;
   Json, Force, Transpose, Plus_One : Boolean := False;

   procedure Parse_Args (First : Positive) is
      I : Positive := First;
      function Next return String is
      begin
         if I + 1 > Argument_Count then
            Fail ("missing value after " & Argument (I));
         end if;
         I := I + 1;
         return Argument (I);
      end Next;
      function Val return Unbounded_String is (To_Unbounded_String (Next));
   begin
      while I <= Argument_Count loop
         declare
            A : constant String := Argument (I);
         begin
            if A = "-o" then
               Out_Path := Val;
            elsif A = "--unembed" then
               Unembed := Val;
            elsif A = "--vocab" then
               Vocab_Path := Val;
            elsif A = "--gain" then
               Gain_Path := Val;
            elsif A = "--gain-plus-one" then
               Plus_One := True;
            elsif A = "--translator" then
               Trans_Path := Val;
            elsif A = "--target" then
               Target_Path := Val;
            elsif A = "--steps" then
               Steps_Opt := Val;
            elsif A = "--dtype" then
               Dtype_Opt := Val;
            elsif A = "--dim" then
               Dim_Opt := Parse_Int (Next, A);
            elsif A = "--bias" then
               Bias_Path := Val;
            elsif A = "--pre-bias" then
               Pre_Path := Val;
            elsif A = "--names" then
               Names_Path := Val;
            elsif A = "--kind" then
               Probe_Kind := Val;
            elsif A = "--tag" then
               Tag_Opt := Val;
            elsif A = "--bias-out" then
               Bias_Out := Val;
            elsif A = "--k" then
               K_Opt := Parse_Int (Next, A);
            elsif A = "--seed" then
               declare
                  N : constant Integer := Parse_Int (Next, A);
               begin
                  if N < 0 then
                     Fail ("--seed must be 0 or more");
                  end if;
                  Seed := Unsigned_64 (N);
               end;
            elsif A = "--split" then
               Split := Parse_Int (Next, A);
            elsif A = "--epochs" then
               Epochs := Parse_Int (Next, A);
            elsif A = "--decay-shift" then
               Decay := Parse_Int (Next, A);
            elsif A = "--controls" then
               Controls := Parse_Int (Next, A);
            elsif A = "--json" then
               Json := True;
            elsif A = "--force" then
               Force := True;
            elsif A = "--transpose" then
               Transpose := True;
            elsif A'Length > 0 and then A (A'First) = '-' then
               Fail ("unknown option " & A);
            else
               if Pos_N = Pos'Last then
                  Fail ("too many arguments");
               end if;
               Pos_N := Pos_N + 1;
               Pos (Pos_N) := To_Unbounded_String (A);
            end if;
         end;
         I := I + 1;
      end loop;
   end Parse_Args;

   procedure Need (N : Natural; What : String) is
   begin
      if Pos_N /= N then
         Fail (What & " needs" & Natural'Image (N) & " file argument(s)");
      end if;
   end Need;

   function P (I : Positive) return String is (To_String (Pos (I)));

   procedure Need_Out (What : String) is
   begin
      if Length (Out_Path) = 0 then
         Fail (What & " needs -o OUT");
      end if;
   end Need_Out;

   function Dt return String is (To_String (Dtype_Opt));

   function Pct (A, B : Natural) return String is
      V : constant Long_Long_Integer :=
        Div_Round_Even (Long_Long_Integer (A) * 10_000, Positive (B));
      F : constant Long_Long_Integer := V mod 100;
   begin
      return Img (V / 100) & "." & (if F < 10 then "0" else "") & Img (F)
        & "%";
   end Pct;

   function Seconds (D : Duration) return String is
      S : String (1 .. 20);
   begin
      Ada.Long_Float_Text_IO.Put (S, Long_Float (D), Aft => 3, Exp => 0);
      return Ada.Strings.Fixed.Trim (S, Ada.Strings.Both) & "s";
   end Seconds;

   Hex_Digit : constant String := "0123456789abcdef";

   --  JSON string body: quote, backslash and control bytes escaped.
   function Json_Str (S : String) return String is
      R : Unbounded_String;
   begin
      for C of S loop
         if C = '"' or else C = '\' then
            Append (R, '\');
            Append (R, C);
         elsif Character'Pos (C) < 32 or else Character'Pos (C) = 127 then
            Append (R, "\u00" & Hex_Digit (1 + Character'Pos (C) / 16)
                    & Hex_Digit (1 + Character'Pos (C) mod 16));
         else
            Append (R, C);
         end if;
      end loop;
      return To_String (R);
   end Json_Str;

   --  Text output. List lines keep their escapes (\\ \n \t \r \xHH);
   --  raw control bytes, which a list may still hold, are shown escaped.
   function Shown (S : String) return String is
      R : Unbounded_String;
   begin
      for C of S loop
         case Character'Pos (C) is
            when 10 => Append (R, "\n");
            when 9  => Append (R, "\t");
            when 13 => Append (R, "\r");
            when 0 .. 8 | 11 .. 12 | 14 .. 31 | 127 =>
               Append (R, "\x" & Hex_Digit (1 + Character'Pos (C) / 16)
                       & Hex_Digit (1 + Character'Pos (C) mod 16));
            when others => Append (R, C);
         end case;
      end loop;
      return To_String (R);
   end Shown;

   ---------------------------------------------------------------------
   --  Messages (hidden states)
   procedure Load_Message (Path : String; H : out Msg.Header) is
      Last : SEO;
      S    : Status;
   begin
      Read_File (Path, CB.Buf_A, Last);
      Msg.Read_Header (CB.Buf_A (0 .. Last), H, S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code) & " at byte " & Img (S.Index));
      end if;
      if H.Steps * H.Dim > CB.Capacity then
         Fail (Path & " has more values than this build's capacity");
      end if;
      Msg.Decode (CB.Buf_A (0 .. Last), H, CB.Exps_A (0 .. H.Steps - 1),
                  CB.Store_A (0 .. H.Steps * H.Dim - 1), S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code)
               & (case S.Code is
                    when Bad_Exponent => " at step " & Img (S.Index + 1),
                    when Bad_Mantissa => " at value " & Img (S.Index),
                    when others       => " at byte " & Img (S.Index)));
      end if;
   end Load_Message;

   function Is_Message (Path : String) return Boolean is
      F : SIO.File_Type;
      B : Ada.Streams.Stream_Element_Array (1 .. 4);
      L : SEO;
   begin
      begin
         SIO.Open (F, SIO.In_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot open " & Path);
      end;
      if SIO.Size (F) < 4 then
         SIO.Close (F);
         return False;
      end if;
      SIO.Read (F, B, L);
      SIO.Close (F);
      return B = [Character'Pos ('N'), Character'Pos ('L'),
                  Character'Pos ('S'), Character'Pos ('E')];
   end Is_Message;

   --  Selected steps (0-based) from --steps "1,5,9" (1-based, increasing).
   N_Sel : Natural := 0;

   procedure Select_Steps (Steps : Positive) is
      S : constant String := To_String (Steps_Opt);
      V : Integer := 0;
      Have : Boolean := False;
      procedure Push is
      begin
         if not Have then
            Fail ("--steps must be a list such as 1,5,9");
         end if;
         if V < 1 or else V > Steps then
            Fail ("--steps:" & Integer'Image (V) & " is outside 1 .."
                  & Integer'Image (Steps));
         end if;
         if N_Sel > 0 and then V - 1 <= Selected (N_Sel - 1) then
            Fail ("--steps must be increasing");
         end if;
         Selected (N_Sel) := V - 1;
         N_Sel := N_Sel + 1;
         V := 0;
         Have := False;
      end Push;
   begin
      N_Sel := 0;
      if S'Length = 0 then
         for I in 0 .. Steps - 1 loop
            Selected (I) := I;
         end loop;
         N_Sel := Steps;
         return;
      end if;
      for C of S loop
         if C in '0' .. '9' then
            if V > 100_000 then
               Fail ("--steps: number too large");
            end if;
            V := V * 10 + (Character'Pos (C) - Character'Pos ('0'));
            Have := True;
         elsif C = ',' then
            Push;
         else
            Fail ("--steps must be a list such as 1,5,9");
         end if;
      end loop;
      Push;
   end Select_Steps;

   ---------------------------------------------------------------------
   --  NLMX reading (streamed, CRC checked at the end) and writing
   Mx_Crc  : Unsigned_32;
   Mx_Pos  : Long_Long_Integer;
   Pre_E, Bias_E : Exponent := 0;
   Names_N : Natural := 0;

   function Kind_Word (K : Mx_Kind) return String is
     (case K is when Translator => "translator", when Probe => "probe",
                when SAE => "sae");

   function Trainer_Word (T : Trainer_Kind) return String is
     (case T is when Imported => "imported", when Class_Mean => "mean",
                when Hinge_SVM => "svm");

   procedure Mx_Read
     (F : SIO.File_Type; N : Long_Long_Integer;
      Into : out Ada.Streams.Stream_Element_Array)
   is
   begin
      Read_At (F, Mx_Pos, Into (Into'First .. Into'First + SEO (N) - 1));
      Mx_Crc := Neuralese.Bytes.CRC32_Update
        (Mx_Crc, Into (Into'First .. Into'First + SEO (N) - 1));
      Mx_Pos := Mx_Pos + N;
   end Mx_Read;

   procedure Mx_Vec
     (Path, What : String; Buf : Ada.Streams.Stream_Element_Array;
      M : out Mantissa_Array; E : out Exponent)
   is
      S : Status;
   begin
      Decode_Vec (Buf, M, E, S);
      if S.Code /= Ok then
         Fail (Path & ": " & What & " " & Code_Name (S.Code)
               & (if S.Code = Bad_Mantissa
                  then " at element " & Img (S.Index + 1) else ""));
      end if;
   end Mx_Vec;

   procedure Mx_Open
     (F : in out SIO.File_Type; Path : String; Want : Mx_Kind;
      H : out Mx_Info)
   is
      Size : constant Long_Long_Integer := File_Bytes (Path);
      S    : Status;
   begin
      if Size < Header_Bytes then
         Fail (Path & ": BAD_LENGTH (shorter than an NLMX header)");
      end if;
      SIO.Open (F, SIO.In_File, Path);
      Mx_Pos := 0;
      Mx_Crc := Neuralese.Bytes.CRC32_Start;
      Mx_Read (F, Header_Bytes, Block);
      Read_Header (Block (0 .. Header_Bytes - 1), Size, H, S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code) & " at byte " & Img (S.Index));
      end if;
      if H.Kind /= Want then
         Fail (Path & ": kind mismatch: this is a " & Kind_Word (H.Kind)
               & " file, not a " & Kind_Word (Want) & " file");
      end if;
      if H.Has_Pre then
         Mx_Read (F, Vec_Bytes (H.Cols), Block);
         Mx_Vec (Path, "pre-bias", Block (0 .. SEO (Vec_Bytes (H.Cols)) - 1),
                 Pre_Bias (0 .. H.Cols - 1), Pre_E);
      end if;
      if H.Has_Bias then
         Mx_Read (F, Vec_Bytes (H.Rows), Block);
         Mx_Vec (Path, "bias", Block (0 .. SEO (Vec_Bytes (H.Rows)) - 1),
                 Bias (0 .. H.Rows - 1), Bias_E);
      end if;
      Names_N := 0;
      if H.Names_Bytes > 0 then
         if H.Names_Bytes > Names_Text'Length then
            Fail (Path & ": names section is larger than this build's buffer");
         end if;
         Mx_Read (F, Long_Long_Integer (H.Names_Bytes), Names_Text);
         Names_Start (0) := 0;
         for I in 0 .. H.Names_Bytes - 1 loop
            if Names_Text (SEO (I)) = 10 then
               if Names_N = H.Rows then
                  Fail (Path & ": names section has more lines than rows");
               end if;
               Names_N := Names_N + 1;
               Names_Start (Names_N) := I + 1;
            end if;
         end loop;
         if Names_N /= H.Rows or else Names_Text (SEO (H.Names_Bytes - 1)) /= 10
         then
            Fail (Path & ": names section must have one line per row");
         end if;
      end if;
   end Mx_Open;

   function Rows_Per_Block (H : Mx_Info) return Positive is
     (Positive (Long_Long_Integer'Max
        (1, Long_Long_Integer'Min
              (Long_Long_Integer (H.Rows),
               Block_Bytes / Vec_Bytes (H.Cols)))));

   procedure Mx_Rows (F : SIO.File_Type; H : Mx_Info; Count : Positive) is
   begin
      Mx_Read (F, Long_Long_Integer (Count) * Vec_Bytes (H.Cols), Block);
   end Mx_Rows;

   --  Row I of the current block into M (cols) and E.
   procedure Mx_Row
     (Path : String; H : Mx_Info; I : Natural; Global : Natural;
      M : out Mantissa_Array; E : out Exponent)
   is
      VB : constant SEO := SEO (Vec_Bytes (H.Cols));
   begin
      Mx_Vec (Path, "row " & Img (Global + 1),
              Block (SEO (I) * VB .. SEO (I) * VB + VB - 1), M, E);
   end Mx_Row;

   procedure Mx_Close (F : in out SIO.File_Type; Path : String) is
      T : Ada.Streams.Stream_Element_Array (0 .. 3);
   begin
      Read_At (F, Mx_Pos, T);
      SIO.Close (F);
      if Neuralese.Bytes.Get_U32 (T, 0)
        /= Neuralese.Bytes.CRC32_Final (Mx_Crc)
      then
         Fail (Path & ": BAD_CHECKSUM");
      end if;
   end Mx_Close;

   --  Whole small matrix: rows into Weights (row-major), Row_Exps.
   procedure Mx_Load (Path : String; Want : Mx_Kind; H : out Mx_Info) is
      F   : SIO.File_Type;
      R0  : Natural := 0;
      Cnt : Positive;
      E   : Exponent;
   begin
      Mx_Open (F, Path, Want, H);
      if H.Rows * H.Cols > Capacity then
         SIO.Close (F);
         Fail (Path & " has more values than this build's capacity");
      end if;
      while R0 < H.Rows loop
         Cnt := Natural'Min (Rows_Per_Block (H), H.Rows - R0);
         Mx_Rows (F, H, Cnt);
         for I in 0 .. Cnt - 1 loop
            Mx_Row (Path, H, I, R0 + I,
                    Weights ((R0 + I) * H.Cols .. (R0 + I + 1) * H.Cols - 1), E);
            Row_Exps (R0 + I) := E;
         end loop;
         R0 := R0 + Cnt;
      end loop;
      Mx_Close (F, Path);
   end Mx_Load;

   W_Crc : Unsigned_32;
   W_Out : SIO.File_Type;

   procedure W_Put (Data : Ada.Streams.Stream_Element_Array) is
   begin
      SIO.Write (W_Out, Data);
      W_Crc := Neuralese.Bytes.CRC32_Update (W_Crc, Data);
   end W_Put;

   procedure W_Begin (Path : String; H : Mx_Info) is
   begin
      Create_Out (W_Out, Path, Force);
      Encode_Header (H, Block (0 .. Header_Bytes - 1));
      W_Crc := Neuralese.Bytes.CRC32_Start;
      W_Put (Block (0 .. Header_Bytes - 1));
   end W_Begin;

   procedure W_Vec (M : Mantissa_Array; E : Exponent) is
      VB : constant SEO := SEO (Vec_Bytes (M'Length));
   begin
      Encode_Vec (M, E, Block (0 .. VB - 1));
      W_Put (Block (0 .. VB - 1));
   end W_Vec;

   function W_End return Unsigned_32 is
      T : Ada.Streams.Stream_Element_Array (0 .. 3);
      C : constant Unsigned_32 := Neuralese.Bytes.CRC32_Final (W_Crc);
   begin
      Neuralese.Bytes.Put_U32 (T, 0, C);
      SIO.Write (W_Out, T);
      SIO.Close (W_Out);
      return C;
   end W_End;

   --  A failed write leaves no partial file behind.
   procedure W_Abort is
   begin
      if SIO.Is_Open (W_Out) then
         SIO.Delete (W_Out);
      end if;
   end W_Abort;

   function Tag_Value return Tag_String is (Tag_Of (To_String (Tag_Opt)));

   function Name_Of (C : Natural) return String is
     (if Names_N > C then Line (Names_Text, Names_Start, C) else Img (C));

   ---------------------------------------------------------------------
   procedure Do_Vocab is
      Rows : Natural;
      Id   : Unsigned_32;
   begin
      if Pos_N /= 2 or else P (1) /= "check" then
         Fail ("vocab needs: check V.txt");
      end if;
      Load_List (P (2), "vocab", Vocab_Text, Vocab_Start, Rows, Id);
      Put_Line ("vocab check: OK rows=" & Img (Rows) & " id=" & Hex (Id)
                & " bytes=" & Img (File_Bytes (P (2))));
   end Do_Vocab;

   ---------------------------------------------------------------------
   --  Translator applied to step St of CB.Store_A (in place).
   procedure Translate_Step (HT : Mx_Info; D : Positive; St : Natural) is
      Lo : constant Natural := St * D;
      Eh : constant Exponent := CB.Exps_A (St);
      W  : Wide;
      E  : Exponent;
      S  : Status;
   begin
      for I in 0 .. D - 1 loop
         W := Dot (Weights (I * D .. I * D + D - 1), Row_Exps (I),
                   CB.Store_A (Lo .. Lo + D - 1), Eh);
         W := Add_Wide (W, As_Wide (CB.Store_A (Lo + I), Eh));
         if HT.Has_Bias then
            W := Add_Wide (W, As_Wide (Bias (I), Bias_E));
         end if;
         Wide_W (I) := W;
      end loop;
      Pack (Wide_W (0 .. D - 1), Row_M (0 .. D - 1), E, S);
      if S.Code /= Ok then
         Fail ("translator: " & Code_Name (S.Code) & " at step "
               & Img (St + 1) & " element " & Img (S.Index + 1));
      end if;
      CB.Store_A (Lo .. Lo + D - 1) := Row_M (0 .. D - 1);
      CB.Exps_A (St) := E;
   end Translate_Step;

   procedure Load_Translator (Path : String; D : Positive; HT : out Mx_Info)
   is
   begin
      Mx_Load (Path, Translator, HT);
      if HT.Cols /= D then
         Fail (Path & ": dim mismatch: translator dim " & Img (HT.Cols)
               & ", hidden states dim " & Img (D));
      end if;
   end Load_Translator;

   ---------------------------------------------------------------------
   procedure Do_Lens is
      H     : Msg.Header;
      D     : Positive;
      Fu    : SIO.File_Type;
      M     : Matrix_Source;
      V     : Natural;
      K     : Positive;
      Vocab_Rows : Natural := 0;
      Id    : Unsigned_32;
      HT    : Mx_Info;
      Rms   : array (0 .. Max_Steps - 1) of Long_Float := [others => 1.0];
      Eg    : Exponent := 0;
      T0    : constant Time := Clock;
      Rounded_Rows : Natural := 0;
      Has_Target : Boolean := False;
   begin
      Need (1, "lens");
      if Length (Unembed) = 0 then
         Fail ("lens needs --unembed W.npy (vocabulary rows x dim)");
      end if;
      Load_Message (P (1), H);
      D := H.Dim;
      Select_Steps (H.Steps);
      if Length (Trans_Path) > 0 then
         Load_Translator (To_String (Trans_Path), D, HT);
         for J in 0 .. N_Sel - 1 loop
            Translate_Step (HT, D, Selected (J));
         end loop;
      end if;
      --  Final RMSNorm gain. Dividing by rms (h) is a positive scale and
      --  does not change the ranking; it is applied to the shown values.
      if Length (Gain_Path) > 0 then
         declare
            N : Natural;
            S : Status;
            E : Exponent;
         begin
            Load_Vector (To_String (Gain_Path), "", Gain (0 .. Max_Dim - 1),
                         N, Eg);
            if N /= D then
               Fail (To_String (Gain_Path) & ": dim mismatch: gain has "
                     & Img (N) & " values, hidden states dim " & Img (D));
            end if;
            if Plus_One then
               Tmp (0 .. D - 1) := [others => 2 ** Frac_Bits];   --  1.0
               Add (Gain (0 .. D - 1), Eg, Tmp (0 .. D - 1), 0,
                    Row_M (0 .. D - 1), E, S);
               if S.Code /= Ok then
                  Fail ("--gain-plus-one: " & Code_Name (S.Code));
               end if;
               Gain (0 .. D - 1) := Row_M (0 .. D - 1);
               Eg := E;
            end if;
            for J in 0 .. N_Sel - 1 loop
               declare
                  St  : constant Natural := Selected (J);
                  Lo  : constant Natural := St * D;
                  Sum : Long_Float := 0.0;
                  X   : Long_Float;
               begin
                  for I in 0 .. D - 1 loop
                     X := Approx (Long_Long_Integer (CB.Store_A (Lo + I)),
                                  Integer (CB.Exps_A (St)));
                     Sum := Sum + X * X;
                  end loop;
                  Rms (St) := Ada.Numerics.Long_Elementary_Functions.Sqrt
                    (Sum / Long_Float (D));
                  if Rms (St) = 0.0 then
                     Rms (St) := 1.0;
                  end if;
                  Mul_Pack (CB.Store_A (Lo .. Lo + D - 1), CB.Exps_A (St),
                            Gain (0 .. D - 1), Eg, Wide_W (0 .. D - 1),
                            Row_M (0 .. D - 1), E, S);
                  if S.Code /= Ok then
                     Fail ("gain: " & Code_Name (S.Code) & " at step "
                           & Img (St + 1));
                  end if;
                  CB.Store_A (Lo .. Lo + D - 1) := Row_M (0 .. D - 1);
                  CB.Exps_A (St) := E;
               end;
            end loop;
         end;
      end if;

      Open_Matrix (Fu, To_String (Unembed), Dt, D, M);
      if M.Cols /= Long_Long_Integer (D) then
         Fail (To_String (Unembed) & ": dim mismatch: unembedding rows have "
               & Img (M.Cols) & " values, hidden states dim " & Img (D));
      end if;
      if M.Rows > Max_Vocab then
         Fail (To_String (Unembed) & ": " & Img (M.Rows)
               & " rows is more than" & Integer'Image (Max_Vocab));
      end if;
      V := Natural (M.Rows);
      if K_Opt < 1 or else K_Opt > Max_Top then
         Fail ("--k must be in 1 .." & Integer'Image (Max_Top));
      end if;
      K := Natural'Min (K_Opt, V);
      if Length (Vocab_Path) > 0 then
         Load_List (To_String (Vocab_Path), "vocab", Vocab_Text, Vocab_Start,
                    Vocab_Rows, Id);
         if Vocab_Rows /= V then
            Fail (To_String (Vocab_Path) & ": vocab mismatch: " & Img (Vocab_Rows)
                  & " tokens, unembedding has " & Img (V) & " rows");
         end if;
      end if;

      Target_Row := [others => -1];
      if Length (Target_Path) > 0 then
         declare
            N  : Natural;
            Fl, Rd : Natural;
            S  : Status;
            Er : Exponent;
         begin
            Load_List (To_String (Target_Path), "ids", Label_Text, Label_Start,
                       N, Id);
            if N /= H.Steps then
               Fail (To_String (Target_Path) & ": ids mismatch: " & Img (N)
                     & " lines, message has " & Img (H.Steps) & " steps");
            end if;
            for St in 0 .. H.Steps - 1 loop
               declare
                  L : constant String := Line (Label_Text, Label_Start, St);
               begin
                  if L /= "-" then
                     Target_Row (St) := Parse_Int (L, "target id");
                     if Target_Row (St) not in 0 .. V - 1 then
                        Fail (To_String (Target_Path) & ": line "
                              & Img (St + 2) & ": id " & L & " is outside 0 .."
                              & Integer'Image (V - 1));
                     end if;
                  end if;
               end;
            end loop;
            for J in 0 .. N_Sel - 1 loop
               declare
                  St : constant Natural := Selected (J);
               begin
                  if Target_Row (St) >= 0 then
                     Has_Target := True;
                     Read_Row (Fu, M, Long_Long_Integer (Target_Row (St)),
                               CB.Buf_B, Row_Bits (0 .. D - 1));
                     Import (M.Kind, Row_Bits (0 .. D - 1), Row_M (0 .. D - 1),
                             Er, Fl, Rd, S);
                     if S.Code /= Ok then
                        Fail (To_String (Unembed) & ": " & Code_Name (S.Code)
                              & " at row " & Img (Target_Row (St) + 1)
                              & " element " & Img (S.Index + 1));
                     end if;
                     Target_Score (St) :=
                       Dot (CB.Store_A (St * D .. St * D + D - 1), CB.Exps_A (St),
                            Row_M (0 .. D - 1), Er);
                     Above (St) := 0;
                  end if;
               end;
            end loop;
         end;
      end if;

      --  One pass over the unembedding; every selected step is scored
      --  against each row while the row is in memory.
      Fills := [others => 0];
      declare
         W   : constant Positive := Neuralese.Floats.Bytes (M.Kind);
         Per : constant Positive :=
           Positive'Max (1, Block_Bytes / (D * W));
         Blk : Matrix_Source := M;
         R0  : Natural := 0;
         Cnt : Positive;
         Er  : Exponent;
         Fl, Rd : Natural;
         S   : Status;
         Sc  : Wide;
      begin
         Blk.Data := 0;
         while R0 < V loop
            Cnt := Natural'Min (Per, V - R0);
            Read_At (Fu, M.Data + Long_Long_Integer (R0) * Long_Long_Integer (D * W),
                     Block (0 .. SEO (Cnt * D * W) - 1));
            for I in 0 .. Cnt - 1 loop
               Get_Row (Block, Blk, Long_Long_Integer (I), False,
                        Row_Bits (0 .. D - 1));
               Import (M.Kind, Row_Bits (0 .. D - 1), Row_M (0 .. D - 1),
                       Er, Fl, Rd, S);
               if S.Code /= Ok then
                  Fail (To_String (Unembed) & ": " & Code_Name (S.Code)
                        & " at row " & Img (R0 + I + 1) & " element "
                        & Img (S.Index + 1));
               end if;
               if Rd > 0 then
                  Rounded_Rows := Rounded_Rows + 1;
               end if;
               for J in 0 .. N_Sel - 1 loop
                  declare
                     St : constant Natural := Selected (J);
                  begin
                     Sc := Dot (CB.Store_A (St * D .. St * D + D - 1),
                                CB.Exps_A (St), Row_M (0 .. D - 1), Er);
                     Offer (Hits (St * Max_Top .. St * Max_Top + K - 1),
                            Fills (St), R0 + I, Sc);
                     if Target_Row (St) >= 0
                       and then Better ((Row => R0 + I, Score => Sc),
                                        (Row => Target_Row (St),
                                         Score => Target_Score (St)))
                     then
                        Above (St) := Above (St) + 1;
                     end if;
                  end;
               end loop;
            end loop;
            R0 := R0 + Cnt;
         end loop;
      end;
      SIO.Close (Fu);

      if not Json then
         Put_Line ("lens: steps=" & Img (N_Sel) & "/" & Img (H.Steps)
                   & " vocab=" & Img (V) & " dim=" & Img (D) & " k=" & Img (K)
                   & " dtype=" & Kind_Name (M.Kind)
                   & " translator=" & (if Length (Trans_Path) > 0 then "yes" else "no")
                   & " gain=" & (if Length (Gain_Path) > 0
                                 then (if Plus_One then "1+g" else "g") else "no")
                   & " rows_rounded=" & Img (Rounded_Rows)
                   & " time=" & Seconds (Clock - T0));
      end if;
      for J in 0 .. N_Sel - 1 loop
         declare
            St   : constant Natural := Selected (J);
            Line_T : Unbounded_String;
            function Tok (R : Natural) return String is
              (if Vocab_Rows > 0 then Line (Vocab_Text, Vocab_Start, R) else "");
            function Val (Sc : Wide) return Long_Float is
              (Approx (Long_Long_Integer (Sc.Mant), Integer (Sc.Exp)) / Rms (St));
         begin
            for I in 0 .. Fills (St) - 1 loop
               declare
                  Ht : constant Hit := Hits (St * Max_Top + I);
               begin
                  if Json then
                     Append (Line_T, (if I > 0 then "," else "")
                             & "{""id"":" & Img (Ht.Row) & ",""tok"":"""
                             & Json_Str (Tok (Ht.Row)) & """,""mant"":"
                             & Img (Long_Long_Integer (Ht.Score.Mant))
                             & ",""exp"":" & Img (Integer (Ht.Score.Exp))
                             & ",""approx"":" & Img (Val (Ht.Score)) & "}");
                  else
                     Append (Line_T, (if I > 0 then ", " else "")
                             & Img (Ht.Row)
                             & (if Vocab_Rows > 0 then " '" & Shown (Tok (Ht.Row)) & "'"
                                else "")
                             & " " & Short (Val (Ht.Score)));
                  end if;
               end;
            end loop;
            if Json then
               Put_Line ("{""op"":""lens"",""step"":" & Img (St + 1)
                         & ",""top"":[" & To_String (Line_T) & "]"
                         & (if Target_Row (St) >= 0 then
                              ",""target"":{""id"":" & Img (Target_Row (St))
                              & ",""rank"":" & Img (Above (St) + 1)
                              & ",""mant"":"
                              & Img (Long_Long_Integer (Target_Score (St).Mant))
                              & ",""exp"":"
                              & Img (Integer (Target_Score (St).Exp)) & "}"
                            else "")
                         & "}");
            else
               Put_Line ("step " & Img (St + 1) & ": " & To_String (Line_T)
                         & (if Target_Row (St) >= 0 then
                              " | target " & Img (Target_Row (St))
                              & (if Vocab_Rows > 0
                                 then " '" & Shown (Tok (Target_Row (St))) & "'" else "")
                              & " rank=" & Img (Above (St) + 1) & " "
                              & Short (Val (Target_Score (St)))
                            else ""));
            end if;
         end;
      end loop;
      if Has_Target and then not Json then
         declare
            Top1, TopK, N : Natural := 0;
         begin
            for J in 0 .. N_Sel - 1 loop
               if Target_Row (Selected (J)) >= 0 then
                  N := N + 1;
                  if Above (Selected (J)) = 0 then
                     Top1 := Top1 + 1;
                  end if;
                  if Above (Selected (J)) < K then
                     TopK := TopK + 1;
                  end if;
               end if;
            end loop;
            Put_Line ("lens targets: top1=" & Img (Top1) & "/" & Img (N)
                      & " top" & Img (K) & "=" & Img (TopK) & "/" & Img (N));
         end;
      end if;
   end Do_Lens;

   ---------------------------------------------------------------------
   --  translator / probe / sae import from a float matrix
   procedure Do_Import (Kind : Mx_Kind) is
      Fin   : SIO.File_Type;
      M     : Matrix_Source;
      Rows, Cols : Long_Long_Integer;
      H     : Mx_Info;
      N     : Natural;
      Id    : Unsigned_32;
      Last  : SEO;
      Fl, Rd : Natural;
      Flushed, Rounded : Long_Long_Integer := 0;
      S     : Status;
      E     : Exponent;
      Names_Bytes : Natural := 0;
      What  : constant String := Kind_Word (Kind) & " import";
   begin
      Need (2, What);
      Need_Out (What);
      Open_Matrix (Fin, P (2), Dt, Natural'Max (Dim_Opt, 0), M);
      Rows := (if Transpose then M.Cols else M.Rows);
      Cols := (if Transpose then M.Rows else M.Cols);
      if Cols > Max_Dim then
         Fail (P (2) & ": rows of" & Long_Long_Integer'Image (Cols)
               & " values; at most" & Integer'Image (Max_Dim));
      end if;
      if Rows > Max_Vocab then
         Fail (P (2) & ":" & Long_Long_Integer'Image (Rows)
               & " rows; at most" & Integer'Image (Max_Vocab));
      end if;
      case Kind is
         when Translator =>
            if Rows /= Cols then
               Fail (P (2) & ": a translator is square; found " & Img (Rows)
                     & " x " & Img (Cols));
            end if;
         when Probe =>
            if Rows > Max_Classes then
               Fail (P (2) & ": a probe has at most" & Integer'Image (Max_Classes)
                     & " classes (rows); found " & Img (Rows)
                     & " (use --transpose for dim x classes)");
            end if;
         when SAE =>
            null;
      end case;
      if Transpose then
         SIO.Close (Fin);
         Read_File (P (2), CB.Buf_A, Last);
      end if;
      H := (Kind => Kind, Tag => Tag_Value, Rows => Natural (Rows),
            Cols => Natural (Cols), Has_Bias => Length (Bias_Path) > 0,
            Has_Pre => Length (Pre_Path) > 0, Trainer => Imported, Seed => 0,
            Names_Bytes => 0);
      if H.Has_Pre and then Kind /= SAE then
         Fail ("--pre-bias is only for sae import");
      end if;
      if H.Has_Bias then
         Load_Vector (To_String (Bias_Path), Dt, Bias, N, Bias_E);
         if N /= H.Rows then
            Fail (To_String (Bias_Path) & ": bias mismatch: " & Img (N)
                  & " values, matrix has " & Img (H.Rows) & " rows");
         end if;
      end if;
      if H.Has_Pre then
         Load_Vector (To_String (Pre_Path), Dt, Pre_Bias, N, Pre_E);
         if N /= H.Cols then
            Fail (To_String (Pre_Path) & ": pre-bias mismatch: " & Img (N)
                  & " values, rows have " & Img (H.Cols));
         end if;
      end if;
      if Length (Names_Path) > 0 then
         if Kind /= Probe then
            Fail ("--names is only for probe import");
         end if;
         Load_List (To_String (Names_Path), "names", Names_Text, Names_Start,
                    N, Id);
         if N /= H.Rows then
            Fail (To_String (Names_Path) & ": names mismatch: " & Img (N)
                  & " names, probe has " & Img (H.Rows) & " classes");
         end if;
         Names_Bytes := Names_Start (N) - Names_Start (0);
         H.Names_Bytes := Names_Bytes;
      end if;
      begin
         W_Begin (To_String (Out_Path), H);
         if H.Has_Pre then
            W_Vec (Pre_Bias (0 .. H.Cols - 1), Pre_E);
         end if;
         if H.Has_Bias then
            W_Vec (Bias (0 .. H.Rows - 1), Bias_E);
         end if;
         if Names_Bytes > 0 then
            W_Put (Names_Text (SEO (Names_Start (0))
                               .. SEO (Names_Start (H.Rows)) - 1));
         end if;
         for R in 0 .. H.Rows - 1 loop
            if Transpose then
               Get_Row (CB.Buf_A, M, Long_Long_Integer (R), True,
                        Row_Bits (0 .. H.Cols - 1));
            else
               Read_Row (Fin, M, Long_Long_Integer (R), CB.Buf_B,
                         Row_Bits (0 .. H.Cols - 1));
            end if;
            Import (M.Kind, Row_Bits (0 .. H.Cols - 1), Row_M (0 .. H.Cols - 1),
                    E, Fl, Rd, S);
            if S.Code /= Ok then
               Fail (P (2) & ": " & Code_Name (S.Code) & " at row "
                     & Img (R + 1) & " element " & Img (S.Index + 1));
            end if;
            Flushed := Flushed + Long_Long_Integer (Fl);
            Rounded := Rounded + Long_Long_Integer (Rd);
            W_Vec (Row_M (0 .. H.Cols - 1), E);
         end loop;
         Id := W_End;
      exception
         when others =>
            W_Abort;
            raise;
      end;
      if not Transpose then
         SIO.Close (Fin);
      end if;
      Put_Line (What & ": OK rows=" & Img (H.Rows) & " cols=" & Img (H.Cols)
                & " dtype=" & Kind_Name (M.Kind)
                & " bias=" & (if H.Has_Bias then "yes" else "no")
                & (if Kind = SAE then " pre_bias="
                   & (if H.Has_Pre then "yes" else "no") else "")
                & (if Kind = Probe then " names="
                   & (if Names_Bytes > 0 then "yes" else "no") else "")
                & " rounded=" & Img (Rounded) & " flushed=" & Img (Flushed)
                & " id=" & Hex (Id) & " out=" & To_String (Out_Path));
   end Do_Import;

   procedure Do_Stats (Kind : Mx_Kind) is
      F   : SIO.File_Type;
      H   : Mx_Info;
      R0  : Natural := 0;
      Cnt : Positive;
      E   : Exponent;
      Emin, Emax : Exponent := 0;
   begin
      Need (2, Kind_Word (Kind) & " stats");
      Mx_Open (F, P (2), Kind, H);
      while R0 < H.Rows loop
         Cnt := Natural'Min (Rows_Per_Block (H), H.Rows - R0);
         Mx_Rows (F, H, Cnt);
         for I in 0 .. Cnt - 1 loop
            Mx_Row (P (2), H, I, R0 + I, Row_M (0 .. H.Cols - 1), E);
            if R0 + I = 0 or else E < Emin then
               Emin := E;
            end if;
            if R0 + I = 0 or else E > Emax then
               Emax := E;
            end if;
         end loop;
         R0 := R0 + Cnt;
      end loop;
      Mx_Close (F, P (2));
      Put_Line (Kind_Word (Kind) & " stats: OK rows=" & Img (H.Rows)
                & " cols=" & Img (H.Cols) & " tag=" & Tag_Text (H.Tag)
                & " trainer=" & Trainer_Word (H.Trainer)
                & (if H.Trainer /= Imported
                   then " seed=" & Img (Long_Long_Integer (H.Seed)) else "")
                & " bias=" & (if H.Has_Bias then "yes" else "no")
                & (if Kind = SAE then " pre_bias="
                   & (if H.Has_Pre then "yes" else "no") else "")
                & (if Kind = Probe then " names="
                   & (if Names_N > 0 then Img (Names_N) else "no") else "")
                & " row_exp=" & Img (Integer (Emin)) & ".."
                & Img (Integer (Emax))
                & " id=" & Hex (Neuralese.Bytes.CRC32_Final (Mx_Crc))
                & " bytes=" & Img (File_Bytes (P (2))));
   end Do_Stats;

   --  Weight rows (and the bias with --bias-out) back to .npy floats.
   procedure Do_Export (Kind : Mx_Kind) is
      F   : SIO.File_Type;
      H   : Mx_Info;
      R0  : Natural := 0;
      Cnt : Positive;
      E   : Exponent;
      Fl  : Natural;
      S   : Status;
      Out_Kind : constant Dtype :=
        (if Length (Dtype_Opt) > 0 then Parse_Kind (Dt) else F32);
      Descr : constant String :=
        (case Out_Kind is when BF16 => "<u2", when F16 => "<f2",
                          when F32 => "<f4", when F64 => "<f8");
      W   : constant Positive := Neuralese.Floats.Bytes (Out_Kind);
      Fo  : SIO.File_Type;

      procedure Put_Row (M : Mantissa_Array; E : Exponent; What : String) is
         Buf : Ada.Streams.Stream_Element_Array (0 .. SEO (M'Length * W) - 1);
      begin
         Export (Out_Kind, M, E, Row_Bits (0 .. M'Length - 1), Fl, S);
         if S.Code /= Ok then
            Fail (P (2) & ": " & Code_Name (S.Code) & " at " & What
                  & " element " & Img (S.Index + 1) & " for "
                  & Kind_Name (Out_Kind));
         end if;
         for I in 0 .. M'Length - 1 loop
            for B in 0 .. W - 1 loop
               Buf (SEO (I * W + B)) := Ada.Streams.Stream_Element
                 (Shift_Right (Row_Bits (I), 8 * B) and 16#FF#);
            end loop;
         end loop;
         SIO.Write (Fo, Buf);
      end Put_Row;
   begin
      Need (2, Kind_Word (Kind) & " export");
      Need_Out (Kind_Word (Kind) & " export");
      Mx_Open (F, P (2), Kind, H);
      Create_Out (Fo, To_String (Out_Path), Force);
      begin
         SIO.Write (Fo, Npy.Header (Descr, H.Rows, H.Cols));
         while R0 < H.Rows loop
            Cnt := Natural'Min (Rows_Per_Block (H), H.Rows - R0);
            Mx_Rows (F, H, Cnt);
            for I in 0 .. Cnt - 1 loop
               Mx_Row (P (2), H, I, R0 + I, Row_M (0 .. H.Cols - 1), E);
               Put_Row (Row_M (0 .. H.Cols - 1), E, "row " & Img (R0 + I + 1));
            end loop;
            R0 := R0 + Cnt;
         end loop;
         Mx_Close (F, P (2));
         SIO.Close (Fo);
      exception
         when others =>
            if SIO.Is_Open (Fo) then
               SIO.Delete (Fo);
            end if;
            raise;
      end;
      if Length (Bias_Out) > 0 then
         if not H.Has_Bias then
            Fail (P (2) & " has no bias");
         end if;
         Create_Out (Fo, To_String (Bias_Out), Force);
         SIO.Write (Fo, Npy.Header (Descr, 1, H.Rows));
         Put_Row (Bias (0 .. H.Rows - 1), Bias_E, "bias");
         SIO.Close (Fo);
      end if;
      Put_Line (Kind_Word (Kind) & " export: OK rows=" & Img (H.Rows)
                & " cols=" & Img (H.Cols) & " dtype=" & Kind_Name (Out_Kind)
                & " out=" & To_String (Out_Path)
                & (if Length (Bias_Out) > 0 then " bias_out=" & To_String (Bias_Out)
                   else ""));
   end Do_Export;

   ---------------------------------------------------------------------
   procedure Do_Translator is
      Sub : constant String := (if Pos_N >= 1 then P (1) else "");
   begin
      if Sub = "import" then
         Do_Import (Translator);
      elsif Sub = "stats" then
         Do_Stats (Translator);
      elsif Sub = "export" then
         Do_Export (Translator);
      elsif Sub = "apply" then
         declare
            H    : Msg.Header;
            HT   : Mx_Info;
            Last : SEO;
         begin
            Need (3, "translator apply");
            Need_Out ("translator apply");
            Load_Message (P (3), H);
            Load_Translator (P (2), H.Dim, HT);
            for St in 0 .. H.Steps - 1 loop
               Translate_Step (HT, H.Dim, St);
            end loop;
            Msg.Encode (H, CB.Exps_A (0 .. H.Steps - 1),
                        CB.Store_A (0 .. H.Steps * H.Dim - 1), CB.Buf_B, Last);
            declare
               F : SIO.File_Type;
            begin
               Create_Out (F, To_String (Out_Path), Force);
               SIO.Write (F, CB.Buf_B (0 .. Last));
               SIO.Close (F);
            end;
            Put_Line ("translator apply: OK steps=" & Img (H.Steps) & " dim="
                      & Img (H.Dim) & " bias="
                      & (if HT.Has_Bias then "yes" else "no")
                      & " out=" & To_String (Out_Path));
         end;
      else
         Fail ("translator needs import, apply, stats or export");
      end if;
   end Do_Translator;

   ---------------------------------------------------------------------
   --  Probe data: rows of STATES at one shared exponent in CB.Store_A.
   procedure Load_Samples
     (Path : String; N, D : out Natural; E : out Exponent;
      Rounded : out Long_Long_Integer)
   is
      Ch : Natural;
   begin
      Rounded := 0;
      E := Exponent'First;
      if Is_Message (Path) then
         declare
            H : Msg.Header;
         begin
            Load_Message (Path, H);
            N := H.Steps;
            D := H.Dim;
            for St in 0 .. N - 1 loop
               E := Exponent'Max (E, CB.Exps_A (St));
            end loop;
            for St in 0 .. N - 1 loop
               Rescale (CB.Store_A (St * D .. St * D + D - 1), CB.Exps_A (St),
                        E, Ch);
               Rounded := Rounded + Long_Long_Integer (Ch);
            end loop;
         end;
      else
         declare
            F    : SIO.File_Type;
            M    : Matrix_Source;
            Last : SEO;
            Fl, Rd : Natural;
            S    : Status;
            Er   : Exponent;
         begin
            Open_Matrix (F, Path, Dt, Natural'Max (Dim_Opt, 0), M);
            SIO.Close (F);
            if M.Rows > Max_Samples then
               Fail (Path & ": " & Img (M.Rows) & " rows; at most"
                     & Integer'Image (Max_Samples));
            end if;
            if M.Rows * M.Cols > Capacity then
               Fail (Path & " has more values than this build's capacity");
            end if;
            N := Natural (M.Rows);
            D := Natural (M.Cols);
            Read_File (Path, CB.Buf_A, Last);
            for Pass in 1 .. 2 loop
               for R in 0 .. N - 1 loop
                  Get_Row (CB.Buf_A, M, Long_Long_Integer (R), False,
                           Row_Bits (0 .. D - 1));
                  if Pass = 1 then
                     Import (M.Kind, Row_Bits (0 .. D - 1), Row_M (0 .. D - 1),
                             Er, Fl, Rd, S);
                     E := Exponent'Max (E, Er);
                  else
                     Import_Fixed (M.Kind, Row_Bits (0 .. D - 1), E,
                                   CB.Store_A (R * D .. R * D + D - 1),
                                   Fl, Rd, S);
                     Rounded := Rounded + Long_Long_Integer (Rd);
                  end if;
                  if S.Code /= Ok then
                     Fail (Path & ": " & Code_Name (S.Code) & " at row "
                           & Img (R + 1) & " element " & Img (S.Index + 1));
                  end if;
               end loop;
            end loop;
         end;
      end if;
      if N > Max_Samples then
         Fail (Path & ": more than" & Integer'Image (Max_Samples) & " rows");
      end if;
   end Load_Samples;

   --  Labels file -> Labels (0 .. N - 1). With Fixed_Names (a loaded
   --  probe), names must match its classes; otherwise classes are the
   --  distinct names in order of first appearance (into Names_*).
   Class_Line : array (0 .. Max_Classes - 1) of Natural;

   procedure Load_Labels
     (Path : String; N : Natural; Fixed_Classes : Natural;
      Classes : out Natural)
   is
      Rows : Natural;
      Id   : Unsigned_32;
   begin
      Load_List (Path, "labels", Label_Text, Label_Start, Rows, Id);
      if Rows /= N then
         Fail (Path & ": labels mismatch: " & Img (Rows) & " labels for "
               & Img (N) & " rows of states");
      end if;
      Classes := Fixed_Classes;
      for I in 0 .. N - 1 loop
         declare
            L     : constant String := Line (Label_Text, Label_Start, I);
            Found : Integer := -1;
         begin
            if Fixed_Classes > 0 then
               if Names_N > 0 then
                  for C in 0 .. Fixed_Classes - 1 loop
                     if Name_Of (C) = L then
                        Found := C;
                        exit;
                     end if;
                  end loop;
               else
                  begin
                     Found := Integer'Value (L);
                  exception
                     when Constraint_Error =>
                        Found := -1;
                  end;
                  if Found >= Fixed_Classes then
                     Found := -1;
                  end if;
               end if;
               if Found < 0 then
                  Fail (Path & ": line " & Img (I + 2) & ": label '" & L
                        & "' is not a class of this probe");
               end if;
            else
               for C in 0 .. Classes - 1 loop
                  if Line (Label_Text, Label_Start, Class_Line (C)) = L then
                     Found := C;
                     exit;
                  end if;
               end loop;
               if Found < 0 then
                  if Classes = Max_Classes then
                     Fail (Path & ": more than" & Integer'Image (Max_Classes)
                           & " classes");
                  end if;
                  Class_Line (Classes) := I;
                  Found := Classes;
                  Classes := Classes + 1;
               end if;
            end if;
            Labels (I) := Found;
         end;
      end loop;
   end Load_Labels;

   --  Train a probe of Kind on rows Use (labels Lab) into Weights,
   --  Class_Exps, Class_Bias, Eb.
   procedure Train
     (Kind : Trainer_Kind; N, D, C : Positive; E : Exponent;
      Lab : Class_Array; Use_Rows : Index_Array; Eb : out Exponent;
      Updates : out Natural; S : out Status)
   is
   begin
      Updates := 0;
      if Kind = Hinge_SVM then
         Train_SVM
           (Data => CB.Store_A (0 .. N * D - 1), Dim => D, E => E,
            Labels => Lab, Use_Rows => Use_Rows, Classes => C,
            Epochs => Epochs, Decay_Shift => Decay, Seed => Seed,
            W => Weights (0 .. C * D - 1), Ew => Class_Exps (0 .. C - 1),
            Bias => Class_Bias (0 .. C - 1), Eb => Eb,
            Work => Work_W (0 .. C * (D + 1) - 1),
            Order => Order (0 .. Use_Rows'Length - 1),
            Xa => Xa (0 .. D), Neg => Neg (0 .. D), Tmp => Tmp (0 .. D),
            BW => Wide_W (0 .. C - 1), Updates => Updates, S => S);
      else
         Train_Mean
           (Data => CB.Store_A (0 .. N * D - 1), Dim => D, E => E,
            Labels => Lab, Use_Rows => Use_Rows, Classes => C,
            W => Weights (0 .. C * D - 1), Ew => Class_Exps (0 .. C - 1),
            Bias => Class_Bias (0 .. C - 1), Eb => Eb,
            Counts => Class_N (0 .. C - 1), Sums => Sums_C (0 .. C * D - 1),
            BW => Wide_W (0 .. C - 1), S => S);
      end if;
   end Train;

   --  Seeded split of 0 .. N - 1 into Train_Rows (NT) and Test_Rows.
   procedure Make_Split (N : Positive; NT : out Natural) is
      St : Unsigned_64 := Seed;
   begin
      if Split < 1 or else Split > 99 then
         Fail ("--split must be in 1 .. 99 (percent of rows for training)");
      end if;
      for I in 0 .. N - 1 loop
         Perm (I) := I;
      end loop;
      Shuffle (Perm (0 .. N - 1), St);
      NT := N * Split / 100;
      if NT < 1 or else NT >= N then
         Fail ("--split" & Integer'Image (Split) & " leaves no training or no"
               & " test rows for" & Integer'Image (N) & " rows");
      end if;
      Train_Rows (0 .. NT - 1) := Perm (0 .. NT - 1);
      Test_Rows (0 .. N - NT - 1) := Perm (NT .. N - 1);
   end Make_Split;

   --  Shuffled-label controls: R probes trained on the training rows with
   --  their labels permuted (seed + r), scored on the test rows with the
   --  true labels. Returns the summed and the largest correct count.
   procedure Run_Controls
     (Kind : Trainer_Kind; N, D, C : Positive; E : Exponent;
      NT : Positive; Sum, Max_C, Done : out Natural)
   is
      St      : Unsigned_64;
      Eb      : Exponent;
      Upd     : Natural;
      S       : Status;
      Correct : Natural;
   begin
      Sum := 0;
      Max_C := 0;
      Done := 0;
      for R in 1 .. Controls loop
         St := Seed + Unsigned_64 (R);
         for I in 0 .. NT - 1 loop
            Order (I) := I;
         end loop;
         Shuffle (Order (0 .. NT - 1), St);
         Ctl_Labels (0 .. N - 1) := Labels (0 .. N - 1);
         for I in 0 .. NT - 1 loop
            Ctl_Labels (Train_Rows (I)) := Labels (Train_Rows (Order (I)));
         end loop;
         --  Order is reused by the SVM trainer; the control labels are set.
         Train (Kind, N, D, C, E, Ctl_Labels (0 .. N - 1),
                Train_Rows (0 .. NT - 1), Eb, Upd, S);
         if S.Code = Ok then
            Evaluate (Weights (0 .. C * D - 1), D, Class_Exps (0 .. C - 1),
                      Class_Bias (0 .. C - 1), Eb, CB.Store_A (0 .. N * D - 1),
                      E, Labels (0 .. N - 1), Test_Rows (0 .. N - NT - 1),
                      Correct, Confusion (0 .. C * C - 1));
            Sum := Sum + Correct;
            Max_C := Natural'Max (Max_C, Correct);
            Done := Done + 1;
         end if;
      end loop;
   end Run_Controls;

   function Majority (N_Use : Natural; Use_Rows : Index_Array; C : Positive)
     return Natural
   is
      Best : Natural := 0;
   begin
      Class_N (0 .. C - 1) := [others => 0];
      for I in 0 .. N_Use - 1 loop
         Class_N (Labels (Use_Rows (I))) := Class_N (Labels (Use_Rows (I))) + 1;
      end loop;
      for K in 1 .. C - 1 loop
         if Class_N (K) > Class_N (Best) then
            Best := K;
         end if;
      end loop;
      return Best;
   end Majority;

   procedure Report_Eval
     (Op : String; Correct, Total : Natural; Base : Natural;
      Ctl_Sum, Ctl_Max, Ctl_Done : Natural; C : Positive)
   is
      Sel : Long_Long_Integer;
   begin
      Put (Op & ": accuracy " & Img (Correct) & "/" & Img (Total) & " ("
           & Pct (Correct, Total) & ") majority " & Img (Base) & "/"
           & Img (Total) & " (" & Pct (Base, Total) & ")");
      if Ctl_Done > 0 then
         Sel := Div_Round_Even
           ((Long_Long_Integer (Correct) * Long_Long_Integer (Ctl_Done)
             - Long_Long_Integer (Ctl_Sum)) * 10_000,
            Ctl_Done * Total);
         Put (" shuffled-label control x" & Img (Ctl_Done) & " mean "
              & Pct (Ctl_Sum, Ctl_Done * Total) & " max " & Img (Ctl_Max) & "/"
              & Img (Total) & " selectivity "
              & (if Sel >= 0 then "+" else "-")
              & Img (abs Sel / 100) & "."
              & (if abs Sel mod 100 < 10 then "0" else "")
              & Img (abs Sel mod 100) & " pts");
      end if;
      New_Line;
      if C <= 16 then
         for L in 0 .. C - 1 loop
            declare
               R : Unbounded_String;
            begin
               for K in 0 .. C - 1 loop
                  Append (R, " " & Img (Confusion (L * C + K)));
               end loop;
               Put_Line ("confusion '" & Shown (Name_Of (L)) & "':" & To_String (R));
            end;
         end loop;
      end if;
      Put_Line ("note: decodable is not the same as used by the model;"
                & " test use by ablation (roadmap item 7)");
   end Report_Eval;

   procedure Save_Probe (H : Mx_Info; D, C : Positive; Eb : Exponent;
                         Id : out Unsigned_32)
   is
   begin
      W_Begin (To_String (Out_Path), H);
      W_Vec (Class_Bias (0 .. C - 1), Eb);
      for K in 0 .. C - 1 loop
         declare
            L : constant String := Name_Of (K);
            B : Ada.Streams.Stream_Element_Array (0 .. SEO (L'Length));
         begin
            for J in L'Range loop
               B (SEO (J - L'First)) := Character'Pos (L (J));
            end loop;
            B (B'Last) := 10;
            W_Put (B);
         end;
      end loop;
      for K in 0 .. C - 1 loop
         W_Vec (Weights (K * D .. K * D + D - 1), Class_Exps (K));
      end loop;
      Id := W_End;
   exception
      when others =>
         W_Abort;
         raise;
   end Save_Probe;

   procedure Do_Probe_Train is
      N, D, C, NT : Natural;
      E       : Exponent;
      Rounded : Long_Long_Integer;
      Kind    : Trainer_Kind := Class_Mean;
      Eb      : Exponent;
      Upd     : Natural;
      S       : Status;
      Correct : Natural;
      Ctl_Sum, Ctl_Max, Ctl_Done : Natural;
      Id      : Unsigned_32;
      T0      : constant Time := Clock;
      T1      : Time;
      Names_Len : Natural := 0;
   begin
      Need (3, "probe train");
      Need_Out ("probe train");
      if To_String (Probe_Kind) = "svm" then
         Kind := Hinge_SVM;
      elsif Length (Probe_Kind) > 0 and then To_String (Probe_Kind) /= "mean" then
         Fail ("--kind must be mean or svm");
      end if;
      if Epochs < 1 or else Epochs > 1_000 then
         Fail ("--epochs must be in 1 .. 1000");
      end if;
      if Decay < 0 or else Decay > 16 then
         Fail ("--decay-shift must be in 0 .. 16 (0 = no decay)");
      end if;
      if Controls < 0 or else Controls > 100 then
         Fail ("--controls must be in 0 .. 100");
      end if;
      Load_Samples (P (2), N, D, E, Rounded);
      if N < 2 then
         Fail ("probe train needs at least 2 rows");
      end if;
      Names_N := 0;
      Load_Labels (P (3), N, 0, C);
      if C < 2 then
         Fail (P (3) & ": needs at least 2 classes");
      end if;
      if C * D > Class_Values then
         Fail ("classes x dim is more than" & Integer'Image (Class_Values)
               & " in this build");
      end if;
      if Kind = Hinge_SVM and then D >= Max_Dim then
         Fail ("svm needs dim below" & Integer'Image (Max_Dim));
      end if;
      --  Class names from the labels file, in class order.
      Names_Start (0) := 0;
      for K in 0 .. C - 1 loop
         declare
            L : constant String := Line (Label_Text, Label_Start, Class_Line (K));
         begin
            if Names_Len + L'Length + 1 > Names_Text'Length then
               Fail ("class names are too long");
            end if;
            for J in L'Range loop
               Names_Text (SEO (Names_Len + J - L'First)) := Character'Pos (L (J));
            end loop;
            Names_Len := Names_Len + L'Length + 1;
            Names_Text (SEO (Names_Len - 1)) := 10;
            Names_Start (K + 1) := Names_Len;
         end;
      end loop;
      Names_N := C;
      Make_Split (N, NT);
      Train (Kind, N, D, C, E, Labels (0 .. N - 1), Train_Rows (0 .. NT - 1),
             Eb, Upd, S);
      if S.Code = Empty_Class then
         Fail ("class '" & Shown (Name_Of (S.Index)) & "' has no training rows"
               & " (try another --seed or a larger --split)");
      elsif S.Code /= Ok then
         Fail ("probe train: " & Code_Name (S.Code));
      end if;
      T1 := Clock;
      Save_Probe ((Kind => Probe, Tag => Tag_Value, Rows => C, Cols => D,
                   Has_Bias => True, Has_Pre => False, Trainer => Kind,
                   Seed => Seed, Names_Bytes => Names_Len), D, C, Eb, Id);
      Evaluate (Weights (0 .. C * D - 1), D, Class_Exps (0 .. C - 1),
                Class_Bias (0 .. C - 1), Eb, CB.Store_A (0 .. N * D - 1), E,
                Labels (0 .. N - 1), Test_Rows (0 .. N - NT - 1), Correct,
                Confusion (0 .. C * C - 1));
      declare
         Base_C : constant Natural := Majority (NT, Train_Rows, C);
         Base   : Natural := 0;
         Conf   : constant Count_Array (0 .. C * C - 1) :=
           Confusion (0 .. C * C - 1);
      begin
         for I in 0 .. N - NT - 1 loop
            if Labels (Test_Rows (I)) = Base_C then
               Base := Base + 1;
            end if;
         end loop;
         Put_Line ("probe train: OK kind=" & Trainer_Word (Kind) & " classes="
                   & Img (C) & " dim=" & Img (D) & " rows=" & Img (N)
                   & " train=" & Img (NT) & " test=" & Img (N - NT)
                   & " seed=" & Img (Long_Long_Integer (Seed))
                   & (if Kind = Hinge_SVM then " epochs=" & Img (Epochs)
                      & " decay_shift=" & Img (Decay) & " updates=" & Img (Upd)
                      else "")
                   & " rounded=" & Img (Rounded) & " id=" & Hex (Id)
                   & " time=" & Seconds (T1 - T0) & " out="
                   & To_String (Out_Path));
         Run_Controls (Kind, N, D, C, E, NT, Ctl_Sum, Ctl_Max, Ctl_Done);
         Confusion (0 .. C * C - 1) := Conf;
         Report_Eval ("probe eval (test rows)", Correct, N - NT, Base,
                      Ctl_Sum, Ctl_Max, Ctl_Done, C);
      end;
   end Do_Probe_Train;

   procedure Load_Probe (Path : String; D : Positive; H : out Mx_Info) is
   begin
      Mx_Load (Path, Probe, H);
      if H.Cols /= D then
         Fail (Path & ": dim mismatch: probe dim " & Img (H.Cols)
               & ", states dim " & Img (D));
      end if;
      if H.Rows > Max_Classes then
         Fail (Path & ": more than" & Integer'Image (Max_Classes) & " classes");
      end if;
      --  Mx_Load put the rows in Weights / Row_Exps.
      Class_Exps (0 .. H.Rows - 1) := Row_Exps (0 .. H.Rows - 1);
      if H.Has_Bias then
         Class_Bias (0 .. H.Rows - 1) := Bias (0 .. H.Rows - 1);
      else
         Class_Bias (0 .. H.Rows - 1) := [others => 0];
         Bias_E := 0;
      end if;
   end Load_Probe;

   procedure Do_Probe_Apply is
      N, D    : Natural;
      E       : Exponent;
      Rounded : Long_Long_Integer;
      H       : Mx_Info;
      C       : Class_Id;
      Is_Msg  : constant Boolean := Pos_N = 3 and then Is_Message (P (3));
   begin
      Need (3, "probe apply");
      --  Messages keep their own exponent per step; float files are read
      --  at one shared exponent.
      if Is_Msg then
         declare
            HM : Msg.Header;
         begin
            Load_Message (P (3), HM);
            N := HM.Steps;
            D := HM.Dim;
         end;
      else
         Load_Samples (P (3), N, D, E, Rounded);
      end if;
      Load_Probe (P (2), D, H);
      if not Json then
         Put_Line ("probe apply: rows=" & Img (N) & " classes=" & Img (H.Rows)
                   & " dim=" & Img (D));
      end if;
      for R in 0 .. N - 1 loop
         declare
            Ex : constant Exponent := (if Is_Msg then CB.Exps_A (R) else E);
            X  : Mantissa_Array renames CB.Store_A (R * D .. R * D + D - 1);
            Sc : Wide;
         begin
            C := Classify (Weights (0 .. H.Rows * D - 1), D,
                           Class_Exps (0 .. H.Rows - 1),
                           Class_Bias (0 .. H.Rows - 1), Bias_E, X, Ex);
            Sc := Score (Weights (0 .. H.Rows * D - 1), D,
                         Class_Exps (0 .. H.Rows - 1),
                         Class_Bias (0 .. H.Rows - 1), Bias_E, C, X, Ex);
            if Json then
               Put_Line ("{""op"":""probe apply"",""row"":" & Img (R + 1)
                         & ",""class"":" & Img (C) & ",""name"":"""
                         & Json_Str (Name_Of (C)) & """,""mant"":"
                         & Img (Long_Long_Integer (Sc.Mant)) & ",""exp"":"
                         & Img (Integer (Sc.Exp)) & "}");
            else
               Put_Line (Img (R + 1) & " " & Shown (Name_Of (C)));
            end if;
         end;
      end loop;
   end Do_Probe_Apply;

   procedure Do_Probe_Eval is
      N, D, C, NT : Natural;
      E       : Exponent;
      Rounded : Long_Long_Integer;
      H       : Mx_Info;
      Correct : Natural;
      Ctl_Sum, Ctl_Max, Ctl_Done : Natural := 0;
      Kind    : Trainer_Kind;
      Eb      : Exponent;
   begin
      Need (4, "probe eval");
      if Controls < 0 or else Controls > 100 then
         Fail ("--controls must be in 0 .. 100");
      end if;
      Load_Samples (P (3), N, D, E, Rounded);
      Load_Probe (P (2), D, H);
      C := H.Rows;
      Eb := Bias_E;
      Load_Labels (P (4), N, C, C);
      for I in 0 .. N - 1 loop
         Perm (I) := I;
      end loop;
      Evaluate (Weights (0 .. C * D - 1), D, Class_Exps (0 .. C - 1),
                Class_Bias (0 .. C - 1), Eb, CB.Store_A (0 .. N * D - 1), E,
                Labels (0 .. N - 1), Perm (0 .. N - 1), Correct,
                Confusion (0 .. C * C - 1));
      declare
         Conf : constant Count_Array (0 .. C * C - 1) :=
           Confusion (0 .. C * C - 1);
         Base_C : constant Natural := Majority (N, Perm, C);
         Base   : constant Natural := Class_N (Base_C);
      begin
         Kind := (if H.Trainer = Hinge_SVM then Hinge_SVM else Class_Mean);
         if Kind = Hinge_SVM then
            Seed := H.Seed;
         end if;
         if Controls > 0 and then N >= 2 and then C >= 2 then
            if Kind = Hinge_SVM and then D >= Max_Dim then
               Fail ("svm controls need dim below" & Integer'Image (Max_Dim));
            end if;
            Make_Split (N, NT);
            Run_Controls (Kind, N, D, C, E, NT, Ctl_Sum, Ctl_Max, Ctl_Done);
            --  Controls are scored on their own held-out rows, so they
            --  are reported on their own line, without a selectivity.
            Put_Line ("probe eval: rows=" & Img (N) & " classes=" & Img (C)
                      & " trainer=" & Trainer_Word (H.Trainer)
                      & " controls on a " & Img (Split) & "/"
                      & Img (100 - Split) & " split (seed "
                      & Img (Long_Long_Integer (Seed)) & ", trainer "
                      & Trainer_Word (Kind) & "): mean "
                      & Pct (Ctl_Sum, Natural'Max (1, Ctl_Done) * (N - NT))
                      & " max " & Img (Ctl_Max) & "/" & Img (N - NT));
            Ctl_Done := 0;
         else
            Put_Line ("probe eval: rows=" & Img (N) & " classes=" & Img (C)
                      & " trainer=" & Trainer_Word (H.Trainer));
         end if;
         Confusion (0 .. C * C - 1) := Conf;
         Report_Eval ("probe eval (all rows)", Correct, N, Base, Ctl_Sum,
                      Ctl_Max, Ctl_Done, C);
      end;
   end Do_Probe_Eval;

   procedure Do_Probe is
      Sub : constant String := (if Pos_N >= 1 then P (1) else "");
   begin
      if Sub = "import" then
         Do_Import (Probe);
      elsif Sub = "stats" then
         Do_Stats (Probe);
      elsif Sub = "export" then
         Do_Export (Probe);
      elsif Sub = "train" then
         Do_Probe_Train;
      elsif Sub = "apply" then
         Do_Probe_Apply;
      elsif Sub = "eval" then
         Do_Probe_Eval;
      else
         Fail ("probe needs import, train, apply, eval, stats or export");
      end if;
   end Do_Probe;

   ---------------------------------------------------------------------
   procedure Do_Sae_Encode is
      HM  : Msg.Header;
      H   : Mx_Info;
      F   : SIO.File_Type;
      D   : Positive;
      K   : Positive;
      R0  : Natural := 0;
      Cnt : Positive;
      Er  : Exponent;
      Sc  : Wide;
      S   : Status;
      T0  : constant Time := Clock;
   begin
      Need (3, "sae encode");
      if K_Opt < 1 or else K_Opt > Max_Top then
         Fail ("--k must be in 1 .." & Integer'Image (Max_Top));
      end if;
      Load_Message (P (3), HM);
      D := HM.Dim;
      Select_Steps (HM.Steps);
      Mx_Open (F, P (2), SAE, H);
      if H.Cols /= D then
         Fail (P (2) & ": dim mismatch: sae rows have " & Img (H.Cols)
               & " values, hidden states dim " & Img (D));
      end if;
      K := Natural'Min (K_Opt, H.Rows);
      --  x - pre-bias, once per selected step.
      if H.Has_Pre then
         for I in 0 .. D - 1 loop
            Neg (I) := -Pre_Bias (I);
         end loop;
         for J in 0 .. N_Sel - 1 loop
            declare
               St : constant Natural := Selected (J);
               E  : Exponent;
            begin
               Add (CB.Store_A (St * D .. St * D + D - 1), CB.Exps_A (St),
                    Neg (0 .. D - 1), Pre_E, Row_M (0 .. D - 1), E, S);
               if S.Code /= Ok then
                  Fail ("sae pre-bias: " & Code_Name (S.Code) & " at step "
                        & Img (St + 1));
               end if;
               CB.Store_A (St * D .. St * D + D - 1) := Row_M (0 .. D - 1);
               CB.Exps_A (St) := E;
            end;
         end loop;
      end if;
      Fills := [others => 0];
      Active := [others => 0];
      while R0 < H.Rows loop
         Cnt := Natural'Min (Rows_Per_Block (H), H.Rows - R0);
         Mx_Rows (F, H, Cnt);
         for I in 0 .. Cnt - 1 loop
            Mx_Row (P (2), H, I, R0 + I, Row_M (0 .. D - 1), Er);
            for J in 0 .. N_Sel - 1 loop
               declare
                  St : constant Natural := Selected (J);
               begin
                  Sc := Dot (CB.Store_A (St * D .. St * D + D - 1),
                             CB.Exps_A (St), Row_M (0 .. D - 1), Er);
                  if H.Has_Bias then
                     Sc := Add_Wide (Sc, As_Wide (Bias (R0 + I), Bias_E));
                  end if;
                  --  ReLU: only positive pre-activations are features.
                  if Sc.Mant > 0 then
                     Active (St) := Active (St) + 1;
                     Offer (Hits (St * Max_Top .. St * Max_Top + K - 1),
                            Fills (St), R0 + I, Sc);
                  end if;
               end;
            end loop;
         end loop;
         R0 := R0 + Cnt;
      end loop;
      Mx_Close (F, P (2));
      if not Json then
         Put_Line ("sae encode: steps=" & Img (N_Sel) & "/" & Img (HM.Steps)
                   & " features=" & Img (H.Rows) & " dim=" & Img (D)
                   & " k=" & Img (K) & " time=" & Seconds (Clock - T0));
      end if;
      for J in 0 .. N_Sel - 1 loop
         declare
            St : constant Natural := Selected (J);
            L  : Unbounded_String;
         begin
            for I in 0 .. Fills (St) - 1 loop
               declare
                  Ht : constant Hit := Hits (St * Max_Top + I);
                  V  : constant Long_Float :=
                    Approx (Long_Long_Integer (Ht.Score.Mant),
                            Integer (Ht.Score.Exp));
               begin
                  if Json then
                     Append (L, (if I > 0 then "," else "") & "{""feature"":"
                             & Img (Ht.Row) & ",""mant"":"
                             & Img (Long_Long_Integer (Ht.Score.Mant))
                             & ",""exp"":" & Img (Integer (Ht.Score.Exp))
                             & ",""approx"":" & Img (V) & "}");
                  else
                     Append (L, (if I > 0 then ", " else "") & Img (Ht.Row)
                             & " " & Short (V));
                  end if;
               end;
            end loop;
            if Json then
               Put_Line ("{""op"":""sae encode"",""step"":" & Img (St + 1)
                         & ",""active"":" & Img (Active (St)) & ",""top"":["
                         & To_String (L) & "]}");
            else
               Put_Line ("step " & Img (St + 1) & ": active="
                         & Img (Active (St)) & (if Fills (St) > 0 then " " else "")
                         & To_String (L));
            end if;
         end;
      end loop;
   end Do_Sae_Encode;

   procedure Do_Sae is
      Sub : constant String := (if Pos_N >= 1 then P (1) else "");
   begin
      if Sub = "import" then
         Do_Import (SAE);
      elsif Sub = "stats" then
         Do_Stats (SAE);
      elsif Sub = "export" then
         Do_Export (SAE);
      elsif Sub = "encode" then
         Do_Sae_Encode;
      else
         Fail ("sae needs import, encode, stats or export");
      end if;
   end Do_Sae;

   ---------------------------------------------------------------------
   procedure Run (Command : String) is
   begin
      Parse_Args (2);
      if Command = "lens" then
         Do_Lens;
      elsif Command = "translator" then
         Do_Translator;
      elsif Command = "probe" then
         Do_Probe;
      elsif Command = "sae" then
         Do_Sae;
      else
         Do_Vocab;
      end if;
   end Run;

   procedure Usage is
   begin
      Put_Line ("  neuralese vocab check V.txt");
      Put_Line ("  neuralese lens IN.nlse --unembed W.npy [--dtype T]"
                & " [--vocab V.txt] [--k K] [--gain G.npy [--gain-plus-one]]"
                & " [--translator T.nlmx] [--target IDS.txt] [--steps I,J]"
                & " [--json]");
      Put_Line ("  neuralese translator import A.npy [--bias B.npy]"
                & " [--transpose] -o T.nlmx");
      Put_Line ("  neuralese translator apply T.nlmx IN.nlse -o OUT.nlse");
      Put_Line ("  neuralese probe import W.npy [--bias B.npy] [--names N.txt]"
                & " [--transpose] -o P.nlmx");
      Put_Line ("  neuralese probe train STATES LABELS.txt -o P.nlmx"
                & " [--kind mean|svm] [--seed S] [--split PCT] [--epochs N]"
                & " [--decay-shift D] [--controls R]");
      Put_Line ("  neuralese probe apply P.nlmx STATES [--json]");
      Put_Line ("  neuralese probe eval P.nlmx STATES LABELS.txt"
                & " [--controls R] [--seed S]");
      Put_Line ("  neuralese sae import W.npy [--bias B.npy] [--pre-bias P.npy]"
                & " [--transpose] -o S.nlmx");
      Put_Line ("  neuralese sae encode S.nlmx IN.nlse [--k K] [--steps I,J]"
                & " [--json]");
      Put_Line ("  neuralese translator|probe|sae stats X.nlmx");
      Put_Line ("  neuralese translator|probe|sae export X.nlmx -o W.npy"
                & " [--dtype T] [--bias-out B.npy]");
      Put_Line ("  (writing over an existing file asks first; --force skips"
                & " the question)");
   end Usage;

end Cli_Item5;
