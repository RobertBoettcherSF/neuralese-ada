--  neuralese: command-line tool (the CLI edge; floats and I/O live here,
--  never in the core).
--
--    neuralese import IN -o OUT.nlse [--dtype T] [--dim N] [--exp E]
--                        [--tag TEXT] [--layer N] [--json]
--    neuralese export IN.nlse -o OUT.npy|OUT.bin [--dtype T] [--json]
--    neuralese stats IN.nlse [--json]
--    neuralese dot A.nlse B.nlse [--step I] [--step-b J] [--json]
--    neuralese dist A.nlse B.nlse [--step I] [--step-b J] [--json]
--    neuralese codebook import IN -o CB.nlcb [--dtype T] [--dim N]
--    neuralese codebook train IN... -o CB.nlcb --k K [--iters N] [--seed S]
--    neuralese codebook stats CB.nlcb
--    neuralese encode IN.nlse --codebook CB.nlcb -o OUT.nlsy
--    neuralese fsq IN.nlse --levels L[,L...] --range R [--strict] -o OUT.nlsy
--    neuralese decode IN.nlsy [--codebook CB.nlcb] -o OUT.nlse
--    neuralese fidelity ORIG.nlse BACK.nlse [--symbols S.nlsy]
--    neuralese --version | --help
--
--  T is bf16, f16, f32 or f64. Steps are numbered from 1.
--  Exit status: 0 ok, 1 usage or data error, 2 internal failure.
--  --test-last-chance raises on purpose so the smoke test can check
--  that a failure reports file and line.

with Ada.Command_Line;          use Ada.Command_Line;
with Ada.Exceptions;
with Ada.Long_Float_Text_IO;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Streams;               use Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;     use Ada.Strings.Unbounded;
with Ada.Text_IO;               use Ada.Text_IO;
with Ada.Unchecked_Conversion;
with Interfaces;                use Interfaces;
with Cli_Buffers;               use Cli_Buffers;
with Cli_Capacity;
with Cli_Common;
with Cli_Item5;
with Last_Chance;
with Neuralese;                 use Neuralese;
with Neuralese.Book_Files;
with Neuralese.Codebook;
with Neuralese.Floats;          use Neuralese.Floats;
with Neuralese.FSQ;
with Neuralese.KMeans;
with Neuralese.Messages;        use Neuralese.Messages;
with Neuralese.Scaled;          use Neuralese.Scaled;
with Neuralese.Vectors;         use Neuralese.Vectors;
with Npy;

procedure Neuralese_Cli is

   package SIO renames Ada.Streams.Stream_IO;
   use type SIO.Count;
   use type Neuralese.Book_Files.Sym_Kind;

   Usage_Error : exception;   --  bad arguments or data: message, exit 1

   --  Options
   Command  : Unbounded_String;
   Pos      : array (1 .. 16) of Unbounded_String;
   Pos_N    : Natural := 0;
   Out_Path : Unbounded_String;
   Kind_Opt : Unbounded_String;
   Dim_Opt  : Integer := 0;
   Exp_Opt  : Integer := Integer'First;
   Tag_Opt  : Unbounded_String;
   Layer    : Unsigned_32 := 0;
   Step_A   : Integer := 1;
   Step_B   : Integer := 0;
   Json     : Boolean := False;
   Book_Opt : Unbounded_String;
   K_Opt    : Integer := 0;
   Iters_Opt : Integer := 20;
   Seed_Opt : Unsigned_64 := 1;
   Levels_Opt : Unbounded_String;
   Range_Opt  : Unbounded_String;
   Strict   : Boolean := False;
   Symbols_Opt : Unbounded_String;

   procedure Fail (Msg : String) with No_Return is
   begin
      raise Usage_Error with Msg;
   end Fail;

   function Img (N : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (Long_Long_Integer'Image (N), Ada.Strings.Left));

   function Img (N : Integer) return String is
     (Img (Long_Long_Integer (N)));

   function Img (X : Long_Float) return String is
      S : String (1 .. 40);
   begin
      Ada.Long_Float_Text_IO.Put (S, X, Aft => 9, Exp => 3);
      return Ada.Strings.Fixed.Trim (S, Ada.Strings.Both);
   end Img;

   --  M * 2**E2 as a decimal approximation (the core stays exact).
   function Approx (M : Long_Long_Integer; E2 : Integer) return Long_Float is
     (Long_Float (M) * 2.0 ** E2);

   function Parse_Int (S : String; What : String) return Integer is
   begin
      return Integer'Value (S);
   exception
      when Constraint_Error =>
         Fail ("bad number for " & What & ": " & S);
   end Parse_Int;

   function Parse_Kind (S : String) return Dtype is
   begin
      if S = "bf16" then
         return BF16;
      elsif S = "f16" then
         return F16;
      elsif S = "f32" then
         return F32;
      elsif S = "f64" then
         return F64;
      else
         Fail ("unknown --dtype " & S & " (use bf16, f16, f32 or f64)");
      end if;
   end Parse_Kind;

   function Kind_Name (K : Dtype) return String is
     (case K is
        when BF16 => "bf16", when F16 => "f16",
        when F32  => "f32",  when F64 => "f64");

   function Code_Name (C : Status_Code) return String is
     (Status_Code'Image (C));

   procedure Parse_Args is
      I : Positive := 1;
      function Next return String is
      begin
         if I + 1 > Argument_Count then
            Fail ("missing value after " & Argument (I));
         end if;
         I := I + 1;
         return Argument (I);
      end Next;
   begin
      if Argument_Count = 0 then
         Fail ("no command");
      end if;
      Command := To_Unbounded_String (Argument (1));
      I := 2;
      while I <= Argument_Count loop
         declare
            A : constant String := Argument (I);
         begin
            if A = "-o" then
               Out_Path := To_Unbounded_String (Next);
            elsif A = "--dtype" then
               Kind_Opt := To_Unbounded_String (Next);
            elsif A = "--dim" then
               Dim_Opt := Parse_Int (Next, "--dim");
            elsif A = "--exp" then
               Exp_Opt := Parse_Int (Next, "--exp");
            elsif A = "--tag" then
               Tag_Opt := To_Unbounded_String (Next);
            elsif A = "--layer" then
               declare
                  N : constant Integer := Parse_Int (Next, "--layer");
               begin
                  if N < 0 then
                     Fail ("--layer must be 0 or more");
                  end if;
                  Layer := Unsigned_32 (N);
               end;
            elsif A = "--step" then
               Step_A := Parse_Int (Next, "--step");
            elsif A = "--step-b" then
               Step_B := Parse_Int (Next, "--step-b");
            elsif A = "--json" then
               Json := True;
            elsif A = "--codebook" then
               Book_Opt := To_Unbounded_String (Next);
            elsif A = "--k" then
               K_Opt := Parse_Int (Next, "--k");
            elsif A = "--iters" then
               Iters_Opt := Parse_Int (Next, "--iters");
            elsif A = "--seed" then
               declare
                  N : constant Integer := Parse_Int (Next, "--seed");
               begin
                  if N < 0 then
                     Fail ("--seed must be 0 or more");
                  end if;
                  Seed_Opt := Unsigned_64 (N);
               end;
            elsif A = "--levels" then
               Levels_Opt := To_Unbounded_String (Next);
            elsif A = "--range" then
               Range_Opt := To_Unbounded_String (Next);
            elsif A = "--strict" then
               Strict := True;
            elsif A = "--symbols" then
               Symbols_Opt := To_Unbounded_String (Next);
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
      if Step_B = 0 then
         Step_B := Step_A;
      end if;
   end Parse_Args;

   procedure Need_Positionals (N : Natural) is
   begin
      if Pos_N /= N then
         Fail (To_String (Command) & " needs" & Natural'Image (N)
               & " file argument(s)");
      end if;
   end Need_Positionals;

   --  Whole file into Buf (from index 0); Last is the last index used.
   procedure Read_File
     (Path : String; Buf : out Stream_Element_Array;
      Last : out Stream_Element_Offset)
   is
      F : SIO.File_Type;
   begin
      begin
         SIO.Open (F, SIO.In_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot open " & Path);
      end;
      if Stream_Element_Count (SIO.Size (F)) > Buf'Length then
         SIO.Close (F);
         Fail (Path & " is larger than this build's buffer ("
               & Img (Long_Long_Integer (Buf'Length)) & " bytes, CAPACITY="
               & Cli_Capacity.Name & ")");
      end if;
      if SIO.Size (F) = 0 then
         Last := Buf'First - 1;
      else
         SIO.Read (F, Buf (Buf'First .. Buf'First
                         + Stream_Element_Offset (SIO.Size (F)) - 1), Last);
      end if;
      SIO.Close (F);
   end Read_File;

   procedure Load_Message
     (Path : String; Buf : out Stream_Element_Array;
      Store : out Mantissa_Array; Exps : out Exponent_Array;
      H : out Header)
   is
      Last : Stream_Element_Offset;
      S    : Status;
   begin
      Read_File (Path, Buf, Last);
      Read_Header (Buf (Buf'First .. Last), H, S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code) & " at byte " & Img (S.Index));
      end if;
      if H.Steps * H.Dim > Store'Length then
         Fail (Path & " has more values than this build's capacity");
      end if;
      Decode (Buf (Buf'First .. Last), H,
              Exps (Exps'First .. Exps'First + H.Steps - 1),
              Store (Store'First .. Store'First + H.Steps * H.Dim - 1), S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code)
               & (case S.Code is
                    when Bad_Exponent => " at step " & Img (S.Index + 1),
                    when Bad_Mantissa => " at value " & Img (S.Index),
                    when others       => " at byte " & Img (S.Index)));
      end if;
   end Load_Message;

   procedure Write_File (Path : String; Data : Stream_Element_Array) is
      F : SIO.File_Type;
   begin
      begin
         SIO.Create (F, SIO.Out_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot create " & Path);
      end;
      SIO.Write (F, Data);
      SIO.Close (F);
   end Write_File;

   function Ends_With (S, Suffix : String) return Boolean is
     (S'Length >= Suffix'Length
      and then S (S'Last - Suffix'Length + 1 .. S'Last) = Suffix);

   ---------------------------------------------------------------------
   --  Read a float array file (.npy, or raw with --dtype and --dim) into
   --  Buf_A and check its shape: Steps rows of Dim values of Kind from
   --  byte Data. Steps may be at most Max_Rows.
   procedure Open_Floats
     (In_Path  : String;
      Max_Rows : Positive;
      Kind     : out Dtype;
      Steps    : out Long_Long_Integer;
      Dim      : out Long_Long_Integer;
      Data     : out Stream_Element_Offset)
   is
      Last   : Stream_Element_Offset;
      Have_K : Boolean := Length (Kind_Opt) > 0;
   begin
      Kind := F32;
      if Have_K then
         Kind := Parse_Kind (To_String (Kind_Opt));
      end if;
      Read_File (In_Path, Buf_A, Last);

      if Npy.Is_Npy (Buf_A (0 .. Last)) then
         declare
            Info : Npy.Npy_Info;
            Err  : String (1 .. 120);
            Err_Last : Natural;
         begin
            Npy.Parse (Buf_A (0 .. Last), Info, Err, Err_Last);
            if not Info.Ok then
               Fail (In_Path & ": " & Err (1 .. Err_Last));
            end if;
            declare
               Found : Dtype;
               Raw16 : constant Boolean :=
                 Info.Descr = "<u2" or else Info.Descr = "|V2"
                 or else Info.Descr = "<V2";
            begin
               if Info.Descr = "<f2" then
                  Found := F16;
               elsif Info.Descr = "<f4" then
                  Found := F32;
               elsif Info.Descr = "<f8" then
                  Found := F64;
               elsif Raw16 then
                  if not Have_K or else Kind /= BF16 then
                     Fail (In_Path & ": dtype " & Info.Descr
                           & " needs --dtype bf16");
                  end if;
                  Found := BF16;
               else
                  Fail (In_Path & ": unsupported .npy dtype " & Info.Descr
                        & " (use <f2, <f4, <f8, or <u2/|V2 with --dtype bf16)");
               end if;
               if Have_K and then Kind /= Found then
                  Fail (In_Path & ": --dtype " & To_String (Kind_Opt)
                        & " does not match .npy dtype " & Info.Descr);
               end if;
               Kind := Found;
               Have_K := True;
            end;
            Steps := Info.Steps;
            Dim := Info.Dim;
            Data := Info.Data_Offset;
            if Dim_Opt /= 0 and then Long_Long_Integer (Dim_Opt) /= Dim then
               Fail ("--dim" & Integer'Image (Dim_Opt)
                     & " does not match the .npy last axis " & Img (Dim));
            end if;
         end;
      else
         if not Have_K then
            Fail ("raw input needs --dtype (bf16, f16, f32 or f64)");
         end if;
         if Dim_Opt < 1 then
            Fail ("raw input needs --dim N");
         end if;
         Dim := Long_Long_Integer (Dim_Opt);
         Data := 0;
         declare
            Bytes_In : constant Long_Long_Integer := Long_Long_Integer (Last + 1);
            Row_Bytes : constant Long_Long_Integer :=
              Dim * Long_Long_Integer (Bytes (Kind));
         begin
            if Bytes_In = 0 or else Bytes_In mod Row_Bytes /= 0 then
               Fail (In_Path & ": size " & Img (Bytes_In)
                     & " bytes is not a whole number of rows of "
                     & Img (Row_Bytes) & " bytes");
            end if;
            Steps := Bytes_In / Row_Bytes;
         end;
      end if;

      if Dim < 1 or else Dim > Max_Dim then
         Fail ("dim " & Img (Dim) & " is outside 1 .." & Integer'Image (Max_Dim));
      end if;
      if Steps < 1 or else Steps > Long_Long_Integer (Max_Rows) then
         Fail ("rows " & Img (Steps) & " is outside 1 .."
               & Integer'Image (Max_Rows));
      end if;
      if Steps * Dim > Capacity then
         Fail ("input has more values than this build's capacity");
      end if;
      if Long_Long_Integer (Last + 1) - Long_Long_Integer (Data)
        /= Steps * Dim * Long_Long_Integer (Bytes (Kind))
      then
         Fail (In_Path & ": data length does not match the .npy shape");
      end if;
   end Open_Floats;

   --  Row (0 .. D - 1) := the bit patterns of row St.
   procedure Fill_Row
     (Kind : Dtype; Data : Stream_Element_Offset; St, D : Natural)
   is
      W : constant Positive := Bytes (Kind);
      P : Stream_Element_Offset :=
        Data + Stream_Element_Offset (St) * Stream_Element_Offset (D * W);
      V : Unsigned_64;
   begin
      for I in 0 .. D - 1 loop
         V := 0;
         for B in reverse 0 .. W - 1 loop
            V := Shift_Left (V, 8)
                 or Unsigned_64 (Buf_A (P + Stream_Element_Offset (B)));
         end loop;
         Row (I) := V;
         P := P + Stream_Element_Offset (W);
      end loop;
   end Fill_Row;

   ---------------------------------------------------------------------
   procedure Do_Import is
      In_Path : constant String := To_String (Pos (1));
      Kind    : Dtype;
      Steps, Dim : Long_Long_Integer;
      Data    : Stream_Element_Offset;
      Flushed_Total : Long_Long_Integer := 0;
      Rounded_Total : Long_Long_Integer := 0;
      Hd      : Header;
      Msg_Last : Stream_Element_Offset;
   begin
      Need_Positionals (1);
      if Length (Out_Path) = 0 then
         Fail ("import needs -o OUT.nlse");
      end if;
      Open_Floats (In_Path, Max_Steps, Kind, Steps, Dim, Data);
      if Exp_Opt /= Integer'First
        and then Exp_Opt not in Integer (Exponent'First) .. Integer (Exponent'Last)
      then
         Fail ("--exp must be in" & Exponent'Image (Exponent'First) & " .."
               & Exponent'Image (Exponent'Last));
      end if;

      declare
         D  : constant Natural := Natural (Dim);
         W  : constant Positive := Bytes (Kind);
         Fl, Rd : Natural;
         S  : Status;
      begin
         for St in 0 .. Natural (Steps) - 1 loop
            Fill_Row (Kind, Data, St, D);
            if Exp_Opt = Integer'First then
               Import (Kind, Row (0 .. D - 1),
                       Store_A (St * D .. St * D + D - 1), Exps_A (St), Fl, Rd, S);
            else
               Exps_A (St) := Exponent (Exp_Opt);
               Import_Fixed (Kind, Row (0 .. D - 1), Exponent (Exp_Opt),
                             Store_A (St * D .. St * D + D - 1), Fl, Rd, S);
            end if;
            if S.Code /= Ok then
               Fail (In_Path & ": " & Code_Name (S.Code) & " at step "
                     & Img (St + 1) & " element " & Img (S.Index + 1)
                     & " (byte " & Img (Long_Long_Integer (Data)
                       + Long_Long_Integer ((St * D + S.Index) * W)) & ")");
            end if;
            Flushed_Total := Flushed_Total + Long_Long_Integer (Fl);
            Rounded_Total := Rounded_Total + Long_Long_Integer (Rd);
         end loop;

         Hd.Dim := D;
         Hd.Steps := Natural (Steps);
         Hd.Layer := Layer;
         declare
            T : constant String := To_String (Tag_Opt);
         begin
            if T'Length > Tag_String'Length then
               Fail ("--tag is longer than 16 characters");
            end if;
            for K in T'Range loop
               Hd.Tag (K - T'First + 1) := T (K);
            end loop;
         end;
         Encode (Hd, Exps_A (0 .. Hd.Steps - 1),
                 Store_A (0 .. Hd.Steps * D - 1), Buf_B, Msg_Last);
         Write_File (To_String (Out_Path), Buf_B (0 .. Msg_Last));
      end;

      if Json then
         Put_Line ("{""op"":""import"",""status"":""OK"",""dtype"":"""
                   & Kind_Name (Kind) & """,""steps"":" & Img (Steps)
                   & ",""dim"":" & Img (Dim) & ",""flushed"":"
                   & Img (Flushed_Total) & ",""rounded"":"
                   & Img (Rounded_Total) & "}");
      else
         Put_Line ("import: OK dtype=" & Kind_Name (Kind) & " steps="
                   & Img (Steps) & " dim=" & Img (Dim) & " rounded="
                   & Img (Rounded_Total) & " flushed="
                   & Img (Flushed_Total) & " out=" & To_String (Out_Path));
      end if;
   end Do_Import;

   ---------------------------------------------------------------------
   procedure Do_Export is
      In_Path  : constant String := To_String (Pos (1));
      Out_Name : constant String := To_String (Out_Path);
      Kind     : Dtype := F32;
      H        : Header;
      Flushed_Total : Long_Long_Integer := 0;
      F        : SIO.File_Type;
   begin
      Need_Positionals (1);
      if Out_Name'Length = 0 then
         Fail ("export needs -o OUT.npy or OUT.bin");
      end if;
      if Length (Kind_Opt) > 0 then
         Kind := Parse_Kind (To_String (Kind_Opt));
      end if;
      Load_Message (In_Path, Buf_A, Store_A, Exps_A, H);
      declare
         D  : constant Natural := H.Dim;
         W  : constant Positive := Bytes (Kind);
         Fl : Natural;
         S  : Status;
         P  : Stream_Element_Offset;
      begin
         --  Convert every step first, so a Too_Large error leaves no file.
         for St in 0 .. H.Steps - 1 loop
            Export (Kind, Store_A (St * D .. St * D + D - 1), Exps_A (St),
                    Row (0 .. D - 1), Fl, S);
            if S.Code /= Ok then
               Fail (In_Path & ": " & Code_Name (S.Code) & " for "
                     & Kind_Name (Kind) & " at step " & Img (St + 1)
                     & " element " & Img (S.Index + 1));
            end if;
            Flushed_Total := Flushed_Total + Long_Long_Integer (Fl);
         end loop;
         begin
            SIO.Create (F, SIO.Out_File, Out_Name);
         exception
            when SIO.Name_Error | SIO.Use_Error =>
               Fail ("cannot create " & Out_Name);
         end;
         if Ends_With (Out_Name, ".npy") then
            SIO.Write (F, Npy.Header
                     ((case Kind is
                         when BF16 => "<u2", when F16 => "<f2",
                         when F32  => "<f4", when F64 => "<f8"),
                      H.Steps, D));
         end if;
         for St in 0 .. H.Steps - 1 loop
            Export (Kind, Store_A (St * D .. St * D + D - 1), Exps_A (St),
                    Row (0 .. D - 1), Fl, S);
            P := 0;
            for I in 0 .. D - 1 loop
               for B in 0 .. W - 1 loop
                  Row_Out (P) := Stream_Element
                    (Shift_Right (Row (I), 8 * B) and 16#FF#);
                  P := P + 1;
               end loop;
            end loop;
            SIO.Write (F, Row_Out (0 .. P - 1));
         end loop;
         SIO.Close (F);
      end;
      if Json then
         Put_Line ("{""op"":""export"",""status"":""OK"",""dtype"":"""
                   & Kind_Name (Kind) & """,""steps"":" & Img (H.Steps)
                   & ",""dim"":" & Img (H.Dim) & ",""flushed"":"
                   & Img (Flushed_Total) & "}");
      else
         Put_Line ("export: OK dtype=" & Kind_Name (Kind) & " steps="
                   & Img (H.Steps) & " dim=" & Img (H.Dim) & " flushed="
                   & Img (Flushed_Total) & " out=" & Out_Name);
      end if;
   end Do_Export;

   ---------------------------------------------------------------------
   function Tag_Text (T : Tag_String) return String is
      N : Natural := 0;
   begin
      for C of T loop
         exit when C = Character'Val (0);
         N := N + 1;
      end loop;
      return T (1 .. N);
   end Tag_Text;

   procedure Do_Stats is
      In_Path : constant String := To_String (Pos (1));
      H       : Header;
   begin
      Need_Positionals (1);
      Load_Message (In_Path, Buf_A, Store_A, Exps_A, H);
      if Json then
         Put ("{""op"":""stats"",""tag"":""" & Tag_Text (H.Tag)
              & """,""layer"":" & Img (Long_Long_Integer (H.Layer))
              & ",""dim"":" & Img (H.Dim) & ",""steps"":" & Img (H.Steps)
              & ",""step"":[");
      else
         Put_Line ("stats: tag=""" & Tag_Text (H.Tag) & """ layer="
                   & Img (Long_Long_Integer (H.Layer)) & " dim=" & Img (H.Dim)
                   & " steps=" & Img (H.Steps));
      end if;
      for St in 0 .. H.Steps - 1 loop
         declare
            D  : constant Natural := H.Dim;
            V  : Mantissa_Array renames Store_A (St * D .. St * D + D - 1);
            E  : constant Exponent := Exps_A (St);
            Mx : constant Natural := Max_Abs (V);
            Sq : constant Wide := Dot (V, E, V, E);
            E2 : constant Integer := Integer (E) - Frac_Bits;
            W2 : constant Integer := Integer (Sq.Exp) - Frac_Bits;
         begin
            if Json then
               Put ((if St > 0 then "," else "")
                    & "{""exp"":" & Img (Integer (E))
                    & ",""max_abs_mant"":" & Img (Mx)
                    & ",""max_abs"":" & Img (Approx (Long_Long_Integer (Mx), E2))
                    & ",""sq_norm_mant"":" & Img (Long_Long_Integer (Sq.Mant))
                    & ",""sq_norm_exp2"":" & Img (W2)
                    & ",""sq_norm"":"
                    & Img (Approx (Long_Long_Integer (Sq.Mant), W2)) & "}");
            else
               Put_Line ("step " & Img (St + 1) & ": exp=" & Img (Integer (E))
                         & " max_abs="
                         & Img (Approx (Long_Long_Integer (Mx), E2))
                         & " sq_norm="
                         & Img (Approx (Long_Long_Integer (Sq.Mant), W2))
                         & " exact=" & Img (Long_Long_Integer (Sq.Mant))
                         & "*2^" & Img (W2));
            end if;
         end;
      end loop;
      if Json then
         Put_Line ("]}");
      end if;
   end Do_Stats;

   ---------------------------------------------------------------------
   procedure Do_Pair (Is_Dot : Boolean) is
      Op   : constant String := (if Is_Dot then "dot" else "dist");
      HA, HB : Header;
   begin
      Need_Positionals (2);
      Load_Message (To_String (Pos (1)), Buf_A, Store_A, Exps_A, HA);
      Load_Message (To_String (Pos (2)), Buf_B, Store_B, Exps_B, HB);
      if HA.Dim /= HB.Dim then
         Fail ("dims differ:" & Integer'Image (HA.Dim) & " and"
               & Integer'Image (HB.Dim));
      end if;
      if Step_A not in 1 .. HA.Steps then
         Fail ("--step" & Integer'Image (Step_A) & " is outside 1 .."
               & Integer'Image (HA.Steps));
      end if;
      if Step_B not in 1 .. HB.Steps then
         Fail ("--step-b" & Integer'Image (Step_B) & " is outside 1 .."
               & Integer'Image (HB.Steps));
      end if;
      declare
         D  : constant Natural := HA.Dim;
         IA : constant Natural := (Step_A - 1) * D;
         IB : constant Natural := (Step_B - 1) * D;
         R  : constant Wide :=
           (if Is_Dot
            then Dot (Store_A (IA .. IA + D - 1), Exps_A (Step_A - 1),
                      Store_B (IB .. IB + D - 1), Exps_B (Step_B - 1))
            else Sq_Distance
                   (Store_A (IA .. IA + D - 1), Exps_A (Step_A - 1),
                    Store_B (IB .. IB + D - 1), Exps_B (Step_B - 1)));
         E2 : constant Integer := Integer (R.Exp) - Frac_Bits;
         X  : constant Long_Float := Approx (Long_Long_Integer (R.Mant), E2);
         Name : constant String := (if Is_Dot then "dot" else "sq_dist");
      begin
         if Json then
            Put_Line ("{""op"":""" & Op & """,""mant"":"
                      & Img (Long_Long_Integer (R.Mant)) & ",""exp2"":"
                      & Img (E2) & ",""" & Name & """:" & Img (X)
                      & (if Is_Dot then ""
                         else ",""dist"":" & Img (Ada.Numerics.Long_Elementary_Functions.Sqrt (X)))
                      & "}");
         else
            Put_Line (Op & ": " & Name & "=" & Img (X)
                      & (if Is_Dot then ""
                         else " dist=" & Img (Ada.Numerics.Long_Elementary_Functions.Sqrt (X)))
                      & " exact=" & Img (Long_Long_Integer (R.Mant)) & "*2^"
                      & Img (E2));
         end if;
      end;
   end Do_Pair;

   ---------------------------------------------------------------------
   --  Item 3: codebooks, VQ / FSQ symbols, fidelity.

   function Tag_Value return Book_Files.Tag_String is
      T : constant String := To_String (Tag_Opt);
      R : Book_Files.Tag_String := [others => Character'Val (0)];
   begin
      if T'Length > R'Length then
         Fail ("--tag is longer than 16 characters");
      end if;
      for K in T'Range loop
         R (K - T'First + 1) := T (K);
      end loop;
      return R;
   end Tag_Value;

   function Hex (V : Unsigned_32) return String is
      Digits_Hex : constant String := "0123456789abcdef";
      R : String (1 .. 8);
      X : Unsigned_32 := V;
   begin
      for K in reverse R'Range loop
         R (K) := Digits_Hex (Natural (X and 15) + 1);
         X := Shift_Right (X, 4);
      end loop;
      return R;
   end Hex;

   function Is_Message (Path : String) return Boolean is
      F : SIO.File_Type;
      B : Stream_Element_Array (1 .. 4);
      L : Stream_Element_Offset;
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
      return L = 4 and then B = [78, 76, 83, 69];   --  "NLSE"
   end Is_Message;

   --  Rows from Pos (First .. Pos_N) into Store_A, all on one shared
   --  exponent E (the largest row exponent). Each input is an .nlse
   --  message, an .npy file, or raw floats (--dtype, --dim).
   --  Floats are imported once, straight at E (one rounding). Message
   --  rows are shifted from their exponent to E (one rounding).
   --  Rounded counts nonzero values that lost low bits.
   procedure Load_Rows
     (First    : Positive;
      Max_Rows : Positive;
      N        : out Natural;
      Dim      : out Natural;
      E        : out Exponent;
      Rounded  : out Long_Long_Integer)
   is
      H     : Header;
      Kind  : Dtype;
      St, D : Long_Long_Integer;
      Data  : Stream_Element_Offset;
      S     : Status;
      Fl, Rd, Ch : Natural;
      Ex    : Exponent;
      Have_E : Boolean := False;
      Base  : Natural;

      procedure Check_Shape (Path : String; Rows, Width : Long_Long_Integer)
      is
      begin
         if Dim = 0 then
            Dim := Natural (Width);
         elsif Natural (Width) /= Dim then
            Fail (Path & ": dim " & Img (Width) & " differs from "
                  & Img (Dim));
         end if;
         if Long_Long_Integer (N) + Rows > Long_Long_Integer (Max_Rows) then
            Fail ("more than" & Integer'Image (Max_Rows) & " rows in total");
         end if;
         if (Long_Long_Integer (N) + Rows) * Width > Capacity then
            Fail ("rows have more values than this build's capacity");
         end if;
      end Check_Shape;
   begin
      N := 0;
      Dim := 0;
      E := 0;
      Rounded := 0;
      if Pos_N < First then
         Fail ("no input files");
      end if;
      --  Pass 1: shapes and the shared exponent.
      for P in First .. Pos_N loop
         declare
            Path : constant String := To_String (Pos (P));
         begin
            if Is_Message (Path) then
               Load_Message (Path, Buf_A, Store_A, Exps_A, H);
               Check_Shape (Path, Long_Long_Integer (H.Steps),
                            Long_Long_Integer (H.Dim));
               for K in 0 .. H.Steps - 1 loop
                  if not Have_E or else Exps_A (K) > E then
                     E := Exps_A (K);
                     Have_E := True;
                  end if;
               end loop;
               N := N + H.Steps;
            else
               Open_Floats (Path, Max_Rows, Kind, St, D, Data);
               Check_Shape (Path, St, D);
               for K in 0 .. Natural (St) - 1 loop
                  Fill_Row (Kind, Data, K, Natural (D));
                  Import (Kind, Row (0 .. Natural (D) - 1),
                          Store_A (0 .. Natural (D) - 1), Ex, Fl, Rd, S);
                  if S.Code /= Ok then
                     Fail (Path & ": " & Code_Name (S.Code) & " at row "
                           & Img (K + 1) & " element " & Img (S.Index + 1));
                  end if;
                  if not Have_E or else Ex > E then
                     E := Ex;
                     Have_E := True;
                  end if;
               end loop;
               N := N + Natural (St);
            end if;
         end;
      end loop;
      --  Pass 2: fill Store_A at E.
      Base := 0;
      for P in First .. Pos_N loop
         declare
            Path : constant String := To_String (Pos (P));
         begin
            if Is_Message (Path) then
               Load_Message (Path, Buf_A,
                             Store_A (Base * Dim .. Capacity - 1),
                             Exps_A, H);
               for K in 0 .. H.Steps - 1 loop
                  Rescale (Store_A ((Base + K) * Dim .. (Base + K + 1) * Dim - 1),
                           Exps_A (K), E, Ch);
                  Rounded := Rounded + Long_Long_Integer (Ch);
               end loop;
               Base := Base + H.Steps;
            else
               Open_Floats (Path, Max_Rows, Kind, St, D, Data);
               for K in 0 .. Natural (St) - 1 loop
                  Fill_Row (Kind, Data, K, Dim);
                  Import_Fixed
                    (Kind, Row (0 .. Dim - 1), E,
                     Store_A ((Base + K) * Dim .. (Base + K + 1) * Dim - 1),
                     Fl, Rd, S);
                  if S.Code /= Ok then
                     Fail (Path & ": " & Code_Name (S.Code) & " at row "
                           & Img (K + 1) & " element " & Img (S.Index + 1));
                  end if;
                  Rounded := Rounded + Long_Long_Integer (Rd);
               end loop;
               Base := Base + Natural (St);
            end if;
         end;
      end loop;
   end Load_Rows;

   --  A codebook file into Buf_B and Store_B (0 .. K * Dim - 1).
   procedure Load_Book
     (Path : String; H : out Book_Files.Book_Info; Id : out Unsigned_32)
   is
      Last : Stream_Element_Offset;
      S    : Status;
   begin
      Read_File (Path, Buf_B, Last);
      Book_Files.Read_Book_Header (Buf_B (0 .. Last), H, S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code) & " at byte " & Img (S.Index));
      end if;
      if H.K * H.Dim > Capacity then
         Fail (Path & " has more values than this build's capacity");
      end if;
      Book_Files.Decode_Book (Buf_B (0 .. Last), H,
                              Store_B (0 .. H.K * H.Dim - 1), S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code)
               & (if S.Code = Bad_Mantissa then " at value " & Img (S.Index)
                  else ""));
      end if;
      Id := Book_Files.Trailer (Buf_B (0 .. Last));
   end Load_Book;

   procedure Save_Book (Path : String; H : Book_Files.Book_Info) is
      Last : Stream_Element_Offset;
   begin
      Book_Files.Encode_Book (H, Store_B (0 .. H.K * H.Dim - 1), Buf_B, Last);
      Write_File (Path, Buf_B (0 .. Last));
   end Save_Book;

   function Book_Id_Of (H : Book_Files.Book_Info) return Unsigned_32 is
      Last : Stream_Element_Offset;
   begin
      Book_Files.Encode_Book (H, Store_B (0 .. H.K * H.Dim - 1), Buf_B, Last);
      return Book_Files.Trailer (Buf_B (0 .. Last));
   end Book_Id_Of;

   procedure Report_Book
     (Op : String; H : Book_Files.Book_Info; Id : Unsigned_32;
      Extra_Text, Extra_Json : String)
   is
      Mx : constant Natural := Max_Abs (Store_B (0 .. H.K * H.Dim - 1));
      E2 : constant Integer := Integer (H.Ec) - Frac_Bits;
   begin
      if Json then
         Put_Line ("{""op"":""" & Op & """,""status"":""OK"",""k"":"
                   & Img (H.K) & ",""dim"":" & Img (H.Dim) & ",""exp"":"
                   & Img (Integer (H.Ec)) & ",""id"":""" & Hex (Id)
                   & """,""tag"":""" & Tag_Text (H.Tag) & """,""max_abs"":"
                   & Img (Approx (Long_Long_Integer (Mx), E2)) & Extra_Json
                   & "}");
      else
         Put_Line (Op & ": OK k=" & Img (H.K) & " dim=" & Img (H.Dim)
                   & " exp=" & Img (Integer (H.Ec)) & " id=" & Hex (Id)
                   & " tag=" & Tag_Text (H.Tag) & " max_abs="
                   & Img (Approx (Long_Long_Integer (Mx), E2)) & Extra_Text);
      end if;
   end Report_Book;

   procedure Do_Codebook is
      Sub : constant String := (if Pos_N >= 1 then To_String (Pos (1)) else "");
      H   : Book_Files.Book_Info;
      Id  : Unsigned_32;
      N, D : Natural;
      E   : Exponent;
      Rounded : Long_Long_Integer;
   begin
      if Sub = "stats" then
         if Pos_N /= 2 then
            Fail ("codebook stats needs 1 file argument");
         end if;
         Load_Book (To_String (Pos (2)), H, Id);
         Report_Book ("codebook stats", H, Id, "", "");
      elsif Sub = "import" then
         if Pos_N /= 2 then
            Fail ("codebook import needs 1 file argument");
         end if;
         if Length (Out_Path) = 0 then
            Fail ("codebook import needs -o OUT.nlcb");
         end if;
         Load_Rows (2, Max_Codes, N, D, E, Rounded);
         Store_B (0 .. N * D - 1) := Store_A (0 .. N * D - 1);
         H := (Tag => Tag_Value, K => N, Dim => D, Ec => E);
         Save_Book (To_String (Out_Path), H);
         Report_Book ("codebook import", H, Book_Id_Of (H),
                      " rounded=" & Img (Rounded) & " out="
                      & To_String (Out_Path),
                      ",""rounded"":" & Img (Rounded));
      elsif Sub = "train" then
         if Length (Out_Path) = 0 then
            Fail ("codebook train needs -o OUT.nlcb");
         end if;
         if K_Opt < 1 or else K_Opt > Max_Codes then
            Fail ("codebook train needs --k in 1 .." & Integer'Image (Max_Codes));
         end if;
         if Iters_Opt < 1 then
            Fail ("--iters must be 1 or more");
         end if;
         Load_Rows (2, Train_Rows, N, D, E, Rounded);
         if N < K_Opt then
            Fail ("--k" & Integer'Image (K_Opt) & " is more than the"
                  & Integer'Image (N) & " training rows");
         end if;
         if K_Opt * D > Capacity then
            Fail ("codebook would have more values than this build's capacity");
         end if;
         declare
            R : KMeans.Result;
         begin
            KMeans.Train
              (Data   => Store_A (0 .. N * D - 1),
               Dim    => D, E => E, K => K_Opt, Iters => Iters_Opt,
               Seed   => Seed_Opt,
               Codes  => Store_B (0 .. K_Opt * D - 1),
               Assign => Assign (0 .. N - 1),
               Perm   => Perm (0 .. N - 1),
               Counts => Counts (0 .. K_Opt - 1),
               Sums   => Sums (0 .. D - 1),
               R      => R);
            H := (Tag => Tag_Value, K => K_Opt, Dim => D, Ec => E);
            Save_Book (To_String (Out_Path), H);
            Report_Book
              ("codebook train", H, Book_Id_Of (H),
               " rows=" & Img (N) & " iters=" & Img (R.Iterations)
               & " moved_last=" & Img (R.Changed) & " empty=" & Img (R.Empty)
               & " seed=" & Img (Long_Long_Integer (Seed_Opt))
               & " rounded=" & Img (Rounded) & " out=" & To_String (Out_Path),
               ",""rows"":" & Img (N) & ",""iters"":" & Img (R.Iterations)
               & ",""moved_last"":" & Img (R.Changed) & ",""empty"":"
               & Img (R.Empty) & ",""seed"":"
               & Img (Long_Long_Integer (Seed_Opt))
               & ",""rounded"":" & Img (Rounded));
         end;
      else
         Fail ("codebook needs import, train or stats");
      end if;
   end Do_Codebook;

   procedure Write_Symbols_VQ (Path : String; HS : Book_Files.Sym_Info) is
      Last : Stream_Element_Offset;
   begin
      Book_Files.Encode_VQ (HS, Symbols (0 .. HS.Steps - 1), Buf_B, Last);
      Write_File (Path, Buf_B (0 .. Last));
   end Write_Symbols_VQ;

   procedure Do_Encode is
      HB : Book_Files.Book_Info;
      Id : Unsigned_32;
      H  : Header;
      HS : Book_Files.Sym_Info;
      L  : Unbounded_String;
   begin
      Need_Positionals (1);
      if Length (Book_Opt) = 0 then
         Fail ("encode needs --codebook CB.nlcb");
      end if;
      if Length (Out_Path) = 0 then
         Fail ("encode needs -o OUT.nlsy");
      end if;
      Load_Book (To_String (Book_Opt), HB, Id);
      Load_Message (To_String (Pos (1)), Buf_A, Store_A, Exps_A, H);
      if H.Dim /= HB.Dim then
         Fail ("message dim" & Integer'Image (H.Dim) & " differs from codebook"
               & " dim" & Integer'Image (HB.Dim));
      end if;
      Codebook.Encode (Store_B (0 .. HB.K * HB.Dim - 1), HB.Dim, HB.Ec,
                       Store_A (0 .. H.Steps * H.Dim - 1),
                       Exps_A (0 .. H.Steps - 1), Symbols (0 .. H.Steps - 1));
      HS := (Kind => Book_Files.VQ, Steps => H.Steps, Dim => H.Dim,
             Book_Id => Id, K => HB.K, Rm => 0, Er => 0);
      Write_Symbols_VQ (To_String (Out_Path), HS);
      for St in 0 .. H.Steps - 1 loop
         if St > 0 then
            Append (L, (if Json then "," else " "));
         end if;
         Append (L, Img (Integer (Symbols (St))));
      end loop;
      if Json then
         Put_Line ("{""op"":""encode"",""status"":""OK"",""steps"":"
                   & Img (H.Steps) & ",""k"":" & Img (HB.K)
                   & ",""codebook_id"":""" & Hex (Id) & """,""symbols"":["
                   & To_String (L) & "]}");
      else
         Put_Line ("encode: OK steps=" & Img (H.Steps) & " k=" & Img (HB.K)
                   & " codebook_id=" & Hex (Id) & " out="
                   & To_String (Out_Path));
         Put_Line ("symbols: " & To_String (L));
      end if;
   end Do_Encode;

   procedure Parse_Levels (D : Positive) is
      T     : constant String := To_String (Levels_Opt);
      Start : Positive := T'First;
      Count : Natural := 0;
      V     : Integer;
   begin
      if T'Length = 0 then
         Fail ("fsq needs --levels L or --levels L1,L2,...");
      end if;
      for K in T'First .. T'Last + 1 loop
         if K > T'Last or else T (K) = ',' then
            V := Parse_Int (T (Start .. K - 1), "--levels");
            if V not in FSQ.Level_Count then
               Fail ("each level count must be in 2 .."
                     & Integer'Image (FSQ.Max_Levels));
            end if;
            if Count >= D then
               Fail ("--levels has more entries than dim" & Integer'Image (D));
            end if;
            Levels (Count) := V;
            Count := Count + 1;
            Start := K + 1;
         end if;
      end loop;
      if Count = 1 then
         Levels (1 .. D - 1) := [others => Levels (0)];
      elsif Count /= D then
         Fail ("--levels needs 1 entry or dim (" & Img (D) & ") entries, got "
               & Img (Count));
      end if;
   end Parse_Levels;

   --  --range as an exact block floating point value Rm * 2**(Er-16).
   procedure Parse_Range (Rm : out Mantissa; Er : out Exponent) is
      function To_Bits is new Ada.Unchecked_Conversion (Long_Float, Unsigned_64);
      X  : Long_Float;
      M1 : Mantissa_Array (0 .. 0);
      Fl, Rd : Natural;
      S  : Status;
   begin
      if Length (Range_Opt) = 0 then
         Fail ("fsq needs --range R (levels span -R .. +R)");
      end if;
      begin
         X := Long_Float'Value (To_String (Range_Opt));
      exception
         when Constraint_Error =>
            Fail ("bad number for --range: " & To_String (Range_Opt));
      end;
      Import (F64, [0 => To_Bits (X)], M1, Er, Fl, Rd, S);
      if S.Code /= Ok or else M1 (0) <= 0 or else Rd /= 0 then
         Fail ("--range must be a positive number representable exactly"
               & " (got " & To_String (Range_Opt) & ")");
      end if;
      Rm := M1 (0);
   end Parse_Range;

   procedure Do_Fsq is
      H  : Header;
      HS : Book_Files.Sym_Info;
      Rm : Mantissa;
      Er : Exponent;
      Snapped, Total : Long_Long_Integer := 0;
      Sn : Natural;
      S  : Status;
      Last : Stream_Element_Offset;
      L  : Unbounded_String;
   begin
      Need_Positionals (1);
      if Length (Out_Path) = 0 then
         Fail ("fsq needs -o OUT.nlsy");
      end if;
      Load_Message (To_String (Pos (1)), Buf_A, Store_A, Exps_A, H);
      Parse_Levels (H.Dim);
      Parse_Range (Rm, Er);
      declare
         D : constant Positive := H.Dim;
         P : constant Long_Long_Integer := FSQ.Product (Levels (0 .. D - 1));
      begin
         for St in 0 .. H.Steps - 1 loop
            FSQ.Quantize (Store_A (St * D .. St * D + D - 1), Exps_A (St),
                          Levels (0 .. D - 1), Rm, Er, Strict,
                          Idx (St * D .. St * D + D - 1), Sn, S);
            if S.Code /= Ok then
               Fail (To_String (Pos (1)) & ": " & Code_Name (S.Code)
                     & " at step " & Img (St + 1) & " element "
                     & Img (S.Index + 1) & " (outside -R .. +R; drop --strict"
                     & " to snap to the end level)");
            end if;
            Snapped := Snapped + Long_Long_Integer (Sn);
            Total := Total + Long_Long_Integer (D);
            if P <= 2 ** 62 then
               if St > 0 then
                  Append (L, (if Json then "," else " "));
               end if;
               Append (L, Img (FSQ.Pack (Idx (St * D .. St * D + D - 1),
                                         Levels (0 .. D - 1))));
            end if;
         end loop;
         HS := (Kind => Book_Files.FSQ, Steps => H.Steps, Dim => D,
                Book_Id => 0, K => 0, Rm => Rm, Er => Er);
         Book_Files.Encode_FSQ (HS, Levels (0 .. D - 1),
                                Idx (0 .. H.Steps * D - 1), Buf_B, Last);
         Write_File (To_String (Out_Path), Buf_B (0 .. Last));
         if Json then
            Put_Line ("{""op"":""fsq"",""status"":""OK"",""steps"":"
                      & Img (H.Steps) & ",""dim"":" & Img (D)
                      & ",""snapped"":" & Img (Snapped) & ",""values"":"
                      & Img (Total) & ",""strict"":"
                      & (if Strict then "true" else "false")
                      & ",""packed"":"
                      & (if P <= 2 ** 62 then "[" & To_String (L) & "]"
                         else "null") & "}");
         else
            Put_Line ("fsq: OK steps=" & Img (H.Steps) & " dim=" & Img (D)
                      & " snapped=" & Img (Snapped) & "/" & Img (Total)
                      & " out=" & To_String (Out_Path));
            if P <= 2 ** 62 then
               Put_Line ("packed: " & To_String (L));
            end if;
         end if;
      end;
   end Do_Fsq;

   procedure Do_Decode is
      Path : constant String := (if Pos_N >= 1 then To_String (Pos (1)) else "");
      Last : Stream_Element_Offset;
      HS   : Book_Files.Sym_Info;
      HB   : Book_Files.Book_Info;
      Id   : Unsigned_32;
      S    : Status;
      H    : Header;
      Msg_Last : Stream_Element_Offset;
   begin
      Need_Positionals (1);
      if Length (Out_Path) = 0 then
         Fail ("decode needs -o OUT.nlse");
      end if;
      Read_File (Path, Buf_A, Last);
      Book_Files.Read_Sym_Header (Buf_A (0 .. Last), HS, S);
      if S.Code /= Ok then
         Fail (Path & ": " & Code_Name (S.Code) & " at byte " & Img (S.Index));
      end if;
      if HS.Steps * HS.Dim > Capacity then
         Fail (Path & " has more values than this build's capacity");
      end if;
      case HS.Kind is
         when Book_Files.VQ =>
            Book_Files.Decode_VQ (Buf_A (0 .. Last), HS,
                                  Symbols (0 .. HS.Steps - 1), S);
            if S.Code /= Ok then
               Fail (Path & ": " & Code_Name (S.Code)
                     & (if S.Code = Bad_Symbol
                        then " at step " & Img (S.Index + 1) else ""));
            end if;
            if Length (Book_Opt) = 0 then
               Fail ("VQ symbols need --codebook CB.nlcb");
            end if;
            Load_Book (To_String (Book_Opt), HB, Id);
            if Id /= HS.Book_Id or else HB.K /= HS.K or else HB.Dim /= HS.Dim
            then
               Fail ("symbols were made with codebook id " & Hex (HS.Book_Id)
                     & ", but " & To_String (Book_Opt) & " has id " & Hex (Id));
            end if;
            Codebook.Decode (Store_B (0 .. HB.K * HB.Dim - 1), HB.Dim, HB.Ec,
                             Symbols (0 .. HS.Steps - 1),
                             Store_A (0 .. HS.Steps * HS.Dim - 1),
                             Exps_A (0 .. HS.Steps - 1), S);
            if S.Code /= Ok then
               Fail (Path & ": " & Code_Name (S.Code) & " at step "
                     & Img (S.Index + 1));
            end if;
         when Book_Files.FSQ =>
            Book_Files.Decode_FSQ (Buf_A (0 .. Last), HS,
                                   Levels (0 .. HS.Dim - 1),
                                   Idx (0 .. HS.Steps * HS.Dim - 1), S);
            if S.Code /= Ok then
               Fail (Path & ": " & Code_Name (S.Code)
                     & (if S.Code = Bad_Symbol
                        then " at value " & Img (S.Index)
                        elsif S.Code = Bad_Range
                        then " at dim " & Img (S.Index + 1) else ""));
            end if;
            for St in 0 .. HS.Steps - 1 loop
               FSQ.Dequantize (Idx (St * HS.Dim .. (St + 1) * HS.Dim - 1),
                               Levels (0 .. HS.Dim - 1), HS.Rm, HS.Er,
                               Store_A (St * HS.Dim .. (St + 1) * HS.Dim - 1),
                               Exps_A (St));
            end loop;
      end case;
      H.Dim := HS.Dim;
      H.Steps := HS.Steps;
      H.Tag := Tag_Value;
      Encode (H, Exps_A (0 .. H.Steps - 1),
              Store_A (0 .. H.Steps * H.Dim - 1), Buf_B, Msg_Last);
      Write_File (To_String (Out_Path), Buf_B (0 .. Msg_Last));
      if Json then
         Put_Line ("{""op"":""decode"",""status"":""OK"",""kind"":"""
                   & (if HS.Kind = Book_Files.VQ then "vq" else "fsq")
                   & """,""steps"":" & Img (H.Steps) & ",""dim"":"
                   & Img (H.Dim) & "}");
      else
         Put_Line ("decode: OK kind="
                   & (if HS.Kind = Book_Files.VQ then "vq" else "fsq")
                   & " steps=" & Img (H.Steps) & " dim=" & Img (H.Dim)
                   & " out=" & To_String (Out_Path));
      end if;
   end Do_Decode;

   procedure Do_Fidelity is
      HA, HB : Header;
      Worst  : Natural := 0;
      Worst_W : Wide;
      Sum_Err, Sum_Rel : Long_Float := 0.0;
      L      : Unbounded_String;
   begin
      Need_Positionals (2);
      Load_Message (To_String (Pos (1)), Buf_A, Store_A, Exps_A, HA);
      Load_Message (To_String (Pos (2)), Buf_B, Store_B, Exps_B, HB);
      if HA.Dim /= HB.Dim or else HA.Steps /= HB.Steps then
         Fail ("shapes differ: " & Img (HA.Steps) & "x" & Img (HA.Dim)
               & " and " & Img (HB.Steps) & "x" & Img (HB.Dim));
      end if;
      for St in 0 .. HA.Steps - 1 loop
         declare
            D  : constant Natural := HA.Dim;
            A  : Mantissa_Array renames Store_A (St * D .. St * D + D - 1);
            B  : Mantissa_Array renames Store_B (St * D .. St * D + D - 1);
            W  : constant Wide := Sq_Distance (A, Exps_A (St), B, Exps_B (St));
            Nn : constant Wide := Dot (A, Exps_A (St), A, Exps_A (St));
            X  : constant Long_Float :=
              Approx (Long_Long_Integer (W.Mant), Integer (W.Exp) - Frac_Bits);
            Y  : constant Long_Float :=
              Approx (Long_Long_Integer (Nn.Mant), Integer (Nn.Exp) - Frac_Bits);
            Rel : constant Long_Float := (if Y > 0.0 then X / Y else 0.0);
         begin
            if St = 0 or else Compare (W, Worst_W) > 0 then
               Worst := St;
               Worst_W := W;
            end if;
            Sum_Err := Sum_Err + X;
            Sum_Rel := Sum_Rel + Rel;
            if Json then
               if St > 0 then
                  Append (L, ",");
               end if;
               Append (L, "{""step"":" & Img (St + 1) & ",""mant"":"
                       & Img (Long_Long_Integer (W.Mant)) & ",""exp2"":"
                       & Img (Integer (W.Exp) - Frac_Bits) & ",""sq_err"":"
                       & Img (X) & ",""rel_sq_err"":" & Img (Rel) & "}");
            else
               Put_Line ("step " & Img (St + 1) & ": sq_err=" & Img (X)
                         & " rel_sq_err=" & Img (Rel) & " exact="
                         & Img (Long_Long_Integer (W.Mant)) & "*2^"
                         & Img (Integer (W.Exp) - Frac_Bits));
            end if;
         end;
      end loop;
      declare
         N    : constant Long_Float := Long_Float (HA.Steps);
         Code_Text, Code_Json : Unbounded_String;
      begin
         if Length (Symbols_Opt) > 0 then
            declare
               Path : constant String := To_String (Symbols_Opt);
               Last : Stream_Element_Offset;
               HS   : Book_Files.Sym_Info;
               S    : Status;
               Used : Natural := 0;
               Ent  : Long_Float := 0.0;
               P    : Long_Float;
            begin
               Read_File (Path, Buf_B, Last);
               Book_Files.Read_Sym_Header (Buf_B (0 .. Last), HS, S);
               if S.Code /= Ok then
                  Fail (Path & ": " & Code_Name (S.Code));
               end if;
               if HS.Kind /= Book_Files.VQ then
                  Fail ("--symbols needs a VQ symbol file (code usage)");
               end if;
               Book_Files.Decode_VQ (Buf_B (0 .. Last), HS,
                                     Symbols (0 .. HS.Steps - 1), S);
               if S.Code /= Ok then
                  Fail (Path & ": " & Code_Name (S.Code));
               end if;
               Codebook.Usage (Symbols (0 .. HS.Steps - 1), HS.K,
                               Counts (0 .. HS.K - 1));
               for C in 0 .. HS.K - 1 loop
                  if Counts (C) > 0 then
                     Used := Used + 1;
                     P := Long_Float (Counts (C)) / Long_Float (HS.Steps);
                     Ent := Ent - P * Ada.Numerics.Long_Elementary_Functions.Log (P);
                  end if;
               end loop;
               P := Ada.Numerics.Long_Elementary_Functions.Exp (Ent);
               Code_Text := To_Unbounded_String
                 (" k=" & Img (HS.K) & " used=" & Img (Used) & " dead="
                  & Img (HS.K - Used) & " perplexity=" & Img (P));
               Code_Json := To_Unbounded_String
                 (",""k"":" & Img (HS.K) & ",""used"":" & Img (Used)
                  & ",""dead"":" & Img (HS.K - Used) & ",""perplexity"":"
                  & Img (P));
            end;
         end if;
         if Json then
            Put_Line ("{""op"":""fidelity"",""steps"":" & Img (HA.Steps)
                      & ",""dim"":" & Img (HA.Dim) & ",""mean_sq_err"":"
                      & Img (Sum_Err / N) & ",""mean_rel_sq_err"":"
                      & Img (Sum_Rel / N) & ",""worst_step"":"
                      & Img (Worst + 1) & To_String (Code_Json)
                      & ",""per_step"":[" & To_String (L) & "]}");
         else
            Put_Line ("fidelity: steps=" & Img (HA.Steps) & " dim="
                      & Img (HA.Dim) & " mean_sq_err=" & Img (Sum_Err / N)
                      & " mean_rel_sq_err=" & Img (Sum_Rel / N)
                      & " worst_step=" & Img (Worst + 1)
                      & To_String (Code_Text));
         end if;
      end;
   end Do_Fidelity;

   procedure Usage is
   begin
      Put_Line ("usage:");
      Put_Line ("  neuralese import IN -o OUT.nlse [--dtype bf16|f16|f32|f64]"
                & " [--dim N] [--exp E] [--tag TEXT] [--layer N] [--json]");
      Put_Line ("  neuralese export IN.nlse -o OUT.npy|OUT.bin"
                & " [--dtype bf16|f16|f32|f64] [--json]");
      Put_Line ("  neuralese stats IN.nlse [--json]");
      Put_Line ("  neuralese dot A.nlse B.nlse [--step I] [--step-b J] [--json]");
      Put_Line ("  neuralese dist A.nlse B.nlse [--step I] [--step-b J] [--json]");
      Put_Line ("  neuralese codebook import IN.npy|IN.nlse -o CB.nlcb"
                & " [--dtype T] [--dim N] [--tag TEXT] [--json]");
      Put_Line ("  neuralese codebook train IN... -o CB.nlcb --k K"
                & " [--iters N] [--seed S] [--tag TEXT] [--json]");
      Put_Line ("  neuralese codebook stats CB.nlcb [--json]");
      Put_Line ("  neuralese encode IN.nlse --codebook CB.nlcb -o OUT.nlsy"
                & " [--json]");
      Put_Line ("  neuralese fsq IN.nlse --levels L[,L...] --range R"
                & " [--strict] -o OUT.nlsy [--json]");
      Put_Line ("  neuralese decode IN.nlsy [--codebook CB.nlcb] -o OUT.nlse"
                & " [--json]");
      Put_Line ("  neuralese fidelity ORIG.nlse BACK.nlse [--symbols S.nlsy]"
                & " [--json]");
      Cli_Item5.Usage;
      Put_Line ("  neuralese --version | --help");
   end Usage;

begin
   if Argument_Count = 1 and then Argument (1) = "--version" then
      Put_Line ("neuralese-ada v" & Neuralese.Version);
      return;
   elsif Argument_Count = 1 and then Argument (1) = "--help" then
      Usage;
      return;
   elsif Argument_Count = 1 and then Argument (1) = "--test-last-chance" then
      raise Program_Error;
   end if;

   if Argument_Count >= 1 and then Cli_Item5.Handles (Argument (1)) then
      Cli_Item5.Run (Argument (1));
      return;
   end if;

   Parse_Args;
   declare
      C : constant String := To_String (Command);
   begin
      if C = "import" then
         Do_Import;
      elsif C = "export" then
         Do_Export;
      elsif C = "stats" then
         Do_Stats;
      elsif C = "dot" then
         Do_Pair (Is_Dot => True);
      elsif C = "dist" then
         Do_Pair (Is_Dot => False);
      elsif C = "codebook" then
         Do_Codebook;
      elsif C = "encode" then
         Do_Encode;
      elsif C = "decode" then
         Do_Decode;
      elsif C = "fsq" then
         Do_Fsq;
      elsif C = "fidelity" then
         Do_Fidelity;
      else
         Fail ("unknown command: " & C);
      end if;
   end;
exception
   when E : Usage_Error | Cli_Common.Usage_Error =>
      Put_Line (Standard_Error, "neuralese: error: "
                & Ada.Exceptions.Exception_Message (E));
      if Last_Chance.Trace_Wanted then
         Last_Chance.Trace (E);
      end if;
      if Argument_Count = 0 then
         Usage;
      end if;
      Set_Exit_Status (1);
   when E : others =>
      Last_Chance.Report (E);
end Neuralese_Cli;
