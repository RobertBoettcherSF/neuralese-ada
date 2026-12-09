with Ada.Directories;
with Ada.Long_Float_Text_IO;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Neuralese.Bytes;  --  CRC32 only (Floats.Bytes is the byte width)
with Npy;

package body Cli_Common is

   use type SIO.Count;

   procedure Fail (Msg : String) is
   begin
      raise Usage_Error with Msg;
   end Fail;

   function Img (N : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (Long_Long_Integer'Image (N), Ada.Strings.Left));

   function Img (N : Integer) return String is (Img (Long_Long_Integer (N)));

   function Img (X : Long_Float) return String is
      S : String (1 .. 40);
   begin
      Ada.Long_Float_Text_IO.Put (S, X, Aft => 9, Exp => 3);
      return Ada.Strings.Fixed.Trim (S, Ada.Strings.Both);
   end Img;

   function Short (X : Long_Float) return String is
      S : String (1 .. 40);
   begin
      if X /= 0.0 and then (abs X >= 1.0E6 or else abs X < 1.0E-3) then
         Ada.Long_Float_Text_IO.Put (S, X, Aft => 4, Exp => 3);
      else
         Ada.Long_Float_Text_IO.Put (S, X, Aft => 4, Exp => 0);
      end if;
      return Ada.Strings.Fixed.Trim (S, Ada.Strings.Both);
   end Short;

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

   function Code_Name (C : Status_Code) return String is
     (Status_Code'Image (C));

   function Approx (M : Long_Long_Integer; E : Integer) return Long_Float is
     (Long_Float (M) * 2.0 ** (E - Frac_Bits));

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

   function Parse_Int (S : String; What : String) return Integer is
   begin
      return Integer'Value (S);
   exception
      when Constraint_Error =>
         Fail ("bad number for " & What & ": " & S);
   end Parse_Int;

   function Exists (Path : String) return Boolean is
     (Ada.Directories.Exists (Path));

   function File_Bytes (Path : String) return Long_Long_Integer is
      F : SIO.File_Type;
      N : Long_Long_Integer;
   begin
      begin
         SIO.Open (F, SIO.In_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot open " & Path);
      end;
      N := Long_Long_Integer (SIO.Size (F));
      SIO.Close (F);
      return N;
   end File_Bytes;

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
               & Img (Long_Long_Integer (Buf'Length)) & " bytes)");
      end if;
      if SIO.Size (F) = 0 then
         Last := Buf'First - 1;
      else
         SIO.Read (F, Buf (Buf'First .. Buf'First
                         + Stream_Element_Offset (SIO.Size (F)) - 1), Last);
      end if;
      SIO.Close (F);
   end Read_File;

   procedure Create_Out (F : in out SIO.File_Type; Path : String;
                         Force : Boolean)
   is
   begin
      if Exists (Path) and then not Force then
         Ada.Text_IO.Put (Ada.Text_IO.Standard_Error,
                          "neuralese: " & Path
                          & " exists. Are you sure you want to replace it?"
                          & " [y/N] ");
         declare
            Answer : constant String := Ada.Text_IO.Get_Line;
         begin
            if Answer /= "y" and then Answer /= "Y"
              and then Answer /= "yes"
            then
               Fail ("not replaced: " & Path & " (answer y, or use --force)");
            end if;
         end;
      end if;
      begin
         SIO.Create (F, SIO.Out_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot create " & Path);
      end;
   exception
      when Ada.Text_IO.End_Error =>
         Fail ("not replaced: " & Path & " (no answer; use --force)");
   end Create_Out;

   procedure Read_At
     (F : SIO.File_Type; Pos : Long_Long_Integer;
      Buf : out Stream_Element_Array)
   is
      Last : Stream_Element_Offset;
   begin
      SIO.Set_Index (F, SIO.Positive_Count (Pos + 1));
      SIO.Read (F, Buf, Last);
      if Last /= Buf'Last then
         Fail (SIO.Name (F) & ": file ends early at byte "
               & Img (Pos + Long_Long_Integer (Last - Buf'First + 1)));
      end if;
   end Read_At;

   procedure Open_Matrix
     (F : in out SIO.File_Type; Path : String; Kind_Opt : String;
      Dim_Opt : Natural; M : out Matrix_Source)
   is
      Head : Stream_Element_Array (0 .. 65_535 + 16);
      Last : Stream_Element_Offset;
      Size : Long_Long_Integer;
      Have_K : constant Boolean := Kind_Opt'Length > 0;
   begin
      M := (others => <>);
      begin
         SIO.Open (F, SIO.In_File, Path);
      exception
         when SIO.Name_Error | SIO.Use_Error =>
            Fail ("cannot open " & Path);
      end;
      Size := Long_Long_Integer (SIO.Size (F));
      if Size = 0 then
         Fail (Path & " is empty");
      end if;
      SIO.Read (F, Head (0 .. Stream_Element_Offset
                           (Long_Long_Integer'Min (Size, Head'Length)) - 1),
                Last);
      if Have_K then
         M.Kind := Parse_Kind (Kind_Opt);
      end if;
      if Npy.Is_Npy (Head (0 .. Last)) then
         declare
            Info : Npy.Npy_Info;
            Err  : String (1 .. 120);
            Err_Last : Natural;
            Found : Dtype;
         begin
            Npy.Parse (Head (0 .. Last), Info, Err, Err_Last);
            if not Info.Ok then
               Fail (Path & ": " & Err (1 .. Err_Last));
            end if;
            if Info.Descr = "<f2" then
               Found := F16;
            elsif Info.Descr = "<f4" then
               Found := F32;
            elsif Info.Descr = "<f8" then
               Found := F64;
            elsif Info.Descr = "<u2" or else Info.Descr = "|V2"
              or else Info.Descr = "<V2"
            then
               if not Have_K or else M.Kind /= BF16 then
                  Fail (Path & ": dtype " & Info.Descr & " needs --dtype bf16");
               end if;
               Found := BF16;
            else
               Fail (Path & ": unsupported .npy dtype " & Info.Descr
                     & " (use <f2, <f4, <f8, or <u2/|V2 with --dtype bf16)");
            end if;
            if Have_K and then M.Kind /= Found then
               Fail (Path & ": --dtype " & Kind_Opt
                     & " does not match .npy dtype " & Info.Descr);
            end if;
            M.Kind := Found;
            M.Rows := Info.Steps;
            M.Cols := Info.Dim;
            M.Data := Long_Long_Integer (Info.Data_Offset);
         end;
      else
         if not Have_K then
            Fail (Path & ": raw input needs --dtype (bf16, f16, f32 or f64)");
         end if;
         if Dim_Opt < 1 then
            Fail (Path & ": raw input needs its row length");
         end if;
         M.Cols := Long_Long_Integer (Dim_Opt);
         M.Data := 0;
         if Size mod (M.Cols * Long_Long_Integer (Neuralese.Floats.Bytes (M.Kind))) /= 0 then
            Fail (Path & ": size " & Img (Size) & " bytes is not a whole"
                  & " number of rows of " & Img (M.Cols) & " values");
         end if;
         M.Rows := Size / (M.Cols * Long_Long_Integer (Neuralese.Floats.Bytes (M.Kind)));
      end if;
      if M.Cols < 1 or else M.Cols > Max_Dim then
         Fail (Path & ": row length " & Img (M.Cols) & " is outside 1 .."
               & Integer'Image (Max_Dim));
      end if;
      if M.Rows < 1 then
         Fail (Path & " has no rows");
      end if;
      if Size - M.Data /= M.Rows * M.Cols * Long_Long_Integer (Neuralese.Floats.Bytes (M.Kind))
      then
         Fail (Path & ": data length does not match the .npy shape");
      end if;
   end Open_Matrix;

   procedure Bits_From
     (Buf : Stream_Element_Array; P0 : Stream_Element_Offset;
      Stride : Stream_Element_Offset; W : Positive; Bits : out Bits_Array)
   is
      P : Stream_Element_Offset := P0;
      V : Unsigned_64;
   begin
      for I in Bits'Range loop
         V := 0;
         for B in reverse 0 .. W - 1 loop
            V := Shift_Left (V, 8)
                 or Unsigned_64 (Buf (P + Stream_Element_Offset (B)));
         end loop;
         Bits (I) := V;
         P := P + Stride;
      end loop;
   end Bits_From;

   procedure Read_Row
     (F : SIO.File_Type; M : Matrix_Source; R : Long_Long_Integer;
      Buf : out Stream_Element_Array; Bits : out Bits_Array)
   is
      W : constant Positive := Neuralese.Floats.Bytes (M.Kind);
      N : constant Stream_Element_Offset :=
        Stream_Element_Offset (M.Cols) * Stream_Element_Offset (W);
   begin
      Read_At (F, M.Data + R * M.Cols * Long_Long_Integer (W),
               Buf (Buf'First .. Buf'First + N - 1));
      Bits_From (Buf, Buf'First, Stream_Element_Offset (W), W, Bits);
   end Read_Row;

   procedure Get_Row
     (Buf : Stream_Element_Array; M : Matrix_Source;
      R : Long_Long_Integer; Transpose : Boolean; Bits : out Bits_Array)
   is
      W : constant Positive := Neuralese.Floats.Bytes (M.Kind);
   begin
      if Transpose then
         --  Row R of the transpose is column R: stride is one stored row.
         Bits_From (Buf, Stream_Element_Offset (M.Data + R * Long_Long_Integer (W)),
                    Stream_Element_Offset (M.Cols * Long_Long_Integer (W)),
                    W, Bits);
      else
         Bits_From (Buf, Stream_Element_Offset
                      (M.Data + R * M.Cols * Long_Long_Integer (W)),
                    Stream_Element_Offset (W), W, Bits);
      end if;
   end Get_Row;

   Vec_Buf  : Stream_Element_Array (0 .. 8 * Max_Vocab + 65_535 + 16);
   Vec_Bits : Bits_Array (0 .. Max_Dim - 1);

   procedure Load_Vector
     (Path : String; Kind_Opt : String; V : out Mantissa_Array;
      N : out Natural; E : out Exponent)
   is
      F    : SIO.File_Type;
      M    : Matrix_Source;
      Last : Stream_Element_Offset;
      Fl, Rd : Natural;
      S    : Status;
      Ek   : Exponent;
      First : Boolean := True;
      W    : Positive;
      Len, Lo : Natural;
   begin
      V := [others => 0];
      E := 0;
      Open_Matrix (F, Path, Kind_Opt, 1, M);
      SIO.Close (F);
      if M.Cols /= 1 and then M.Rows /= 1 then
         Fail (Path & ": expected a vector, found " & Img (M.Rows) & " x "
               & Img (M.Cols));
      end if;
      N := Natural (M.Rows * M.Cols);
      if N > V'Length then
         Fail (Path & ": " & Img (N) & " values is more than"
               & Natural'Image (V'Length));
      end if;
      Read_File (Path, Vec_Buf, Last);
      W := Neuralese.Floats.Bytes (M.Kind);
      --  Pass 1: the smallest exponent that fits every piece.
      for Pass in 1 .. 2 loop
         Lo := 0;
         while Lo < N loop
            Len := Natural'Min (Max_Dim, N - Lo);
            Bits_From (Vec_Buf, Stream_Element_Offset (M.Data)
                         + Stream_Element_Offset (Lo * W),
                       Stream_Element_Offset (W), W, Vec_Bits (0 .. Len - 1));
            if Pass = 1 then
               Import (M.Kind, Vec_Bits (0 .. Len - 1),
                       V (V'First + Lo .. V'First + Lo + Len - 1), Ek,
                       Fl, Rd, S);
               if S.Code = Ok and then (First or else Ek > E) then
                  E := Ek;
                  First := False;
               end if;
            else
               Import_Fixed (M.Kind, Vec_Bits (0 .. Len - 1), E,
                             V (V'First + Lo .. V'First + Lo + Len - 1),
                             Fl, Rd, S);
            end if;
            if S.Code /= Ok then
               Fail (Path & ": " & Code_Name (S.Code) & " at element "
                     & Img (Lo + S.Index + 1));
            end if;
            Lo := Lo + Len;
         end loop;
      end loop;
   end Load_Vector;

   procedure Load_List
     (Path : String; Kind : String; Text : out Stream_Element_Array;
      Start : out Offset_Array; Rows : out Natural; Id : out Unsigned_32)
   is
      Last   : Stream_Element_Offset;
      P      : Stream_Element_Offset;
      Head   : constant String := "# nl" & Kind & " v1 rows=";
      N      : Natural := 0;
      Lines  : Natural := 0;
      Line_No : Natural;
   begin
      Rows := 0;
      Start := [others => 0];
      Read_File (Path, Text, Last);
      Id := Neuralese.Bytes.CRC32 (Text (Text'First .. Last));
      P := Text'First;
      for C of Head loop
         if P > Last or else Character'Val (Text (P)) /= C then
            Fail (Path & ": first line must be '" & Head & "N'");
         end if;
         P := P + 1;
      end loop;
      while P <= Last and then Character'Val (Text (P)) in '0' .. '9' loop
         if N > 100_000_000 then
            Fail (Path & ": rows is too large");
         end if;
         N := N * 10 + (Natural (Text (P)) - Character'Pos ('0'));
         P := P + 1;
      end loop;
      if P > Last or else Character'Val (Text (P)) /= ASCII.LF then
         Fail (Path & ": first line must be '" & Head & "N'");
      end if;
      if N < 1 or else N > Start'Length - 1 then
         Fail (Path & ": rows=" & Img (N) & " is outside 1 .."
               & Natural'Image (Start'Length - 1));
      end if;
      P := P + 1;
      Start (Start'First) := Natural (P - Text'First);
      Line_No := 2;
      while P <= Last loop
         declare
            C : constant Character := Character'Val (Text (P));
         begin
            if C = ASCII.LF then
               Lines := Lines + 1;
               if Lines > N then
                  Fail (Path & ": more lines than rows=" & Img (N));
               end if;
               Start (Start'First + Lines) := Natural (P - Text'First) + 1;
               Line_No := Line_No + 1;
            elsif C = ASCII.CR then
               Fail (Path & ": line " & Img (Line_No)
                     & " has a raw CR (write it as \r)");
            elsif C = '\' then
               if P = Last then
                  Fail (Path & ": line " & Img (Line_No) & " ends in '\'");
               end if;
               case Character'Val (Text (P + 1)) is
                  when '\' | 'n' | 't' | 'r' =>
                     P := P + 1;
                  when 'x' =>
                     if P + 3 > Last
                       or else Character'Val (Text (P + 2))
                                 not in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F'
                       or else Character'Val (Text (P + 3))
                                 not in '0' .. '9' | 'a' .. 'f' | 'A' .. 'F'
                     then
                        Fail (Path & ": line " & Img (Line_No)
                              & " has a bad \x escape");
                     end if;
                     P := P + 3;
                  when others =>
                     Fail (Path & ": line " & Img (Line_No)
                           & " has an unknown escape (use \\ \n \t \r \xHH)");
               end case;
            end if;
         end;
         P := P + 1;
      end loop;
      if Lines /= N then
         Fail (Path & ": rows=" & Img (N) & " but " & Img (Lines)
               & " lines follow (every line ends with a newline)");
      end if;
      Rows := N;
   end Load_List;

   function Line (Text : Stream_Element_Array; Start : Offset_Array;
                  I : Natural) return String
   is
      A : constant Natural := Start (Start'First + I);
      B : constant Natural := Start (Start'First + I + 1) - 2;
      R : String (1 .. B - A + 1);
   begin
      for K in R'Range loop
         R (K) := Character'Val (Text (Text'First + Stream_Element_Offset (A + K - 1)));
      end loop;
      return R;
   end Line;

   function Tag_Text (T : String) return String is
      N : Natural := 0;
   begin
      for C of T loop
         exit when C = Character'Val (0);
         N := N + 1;
      end loop;
      return T (T'First .. T'First + N - 1);
   end Tag_Text;

   function Tag_Of (S : String) return String is
      R : String (1 .. 16) := [others => Character'Val (0)];
   begin
      if S'Length > 16 then
         Fail ("--tag is longer than 16 characters");
      end if;
      R (1 .. S'Length) := S;
      return R;
   end Tag_Of;

end Cli_Common;
