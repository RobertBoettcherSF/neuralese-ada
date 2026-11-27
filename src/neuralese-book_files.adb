with Neuralese.Bytes; use Neuralese.Bytes;

package body Neuralese.Book_Files is

   use Interfaces;

   Book_Magic : constant String := "NLCB";
   Sym_Magic  : constant String := "NLSY";

   procedure Put_Magic
     (Buf : in out Stream_Element_Array; Magic : String)
   with Pre => Magic'Length = 4 and then Buf'Length >= 4
   is
   begin
      for K in 0 .. 3 loop
         Buf (Buf'First + Stream_Element_Offset (K)) :=
           Character'Pos (Magic (Magic'First + K));
      end loop;
   end Put_Magic;

   procedure Put_Mantissa
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      M : Mantissa)
   is
   begin
      Put_U32 (Buf, At_Pos, To_U32 (Long_Long_Integer (M)));
   end Put_Mantissa;

   procedure Seal
     (Buf : in out Stream_Element_Array; Size : Stream_Element_Count)
   is
      Pos : constant Stream_Element_Offset := Buf'First + Size - Trailer_Bytes;
   begin
      Put_U32 (Buf, Pos, CRC32 (Buf (Buf'First .. Pos - 1)));
   end Seal;

   function Sealed_Ok (Buf : Stream_Element_Array) return Boolean is
     (Get_U32 (Buf, Buf'Last - 3) = CRC32 (Buf (Buf'First .. Buf'Last - 4)));

   function Trailer (Buf : Stream_Element_Array) return Unsigned_32 is
     (Get_U32 (Buf, Buf'Last - 3));

   ------------------------------------------------------------------
   procedure Encode_Book
     (H : Book_Info; Codes : Mantissa_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   is
      Size : constant Stream_Element_Count := Book_Size (H.K, H.Dim);
      Pos  : Stream_Element_Offset := Buf'First + Book_Header;
   begin
      Buf (Buf'First .. Buf'First + Size - 1) := [others => 0];
      Put_Magic (Buf, Book_Magic);
      Put_U16 (Buf, Buf'First + 4, Format_Version);
      for K in H.Tag'Range loop
         Buf (Buf'First + 7 + Stream_Element_Offset (K)) :=
           Character'Pos (H.Tag (K));
      end loop;
      Put_U32 (Buf, Buf'First + 24, Unsigned_32 (H.K));
      Put_U32 (Buf, Buf'First + 28, Unsigned_32 (H.Dim));
      Put_U16 (Buf, Buf'First + 32, To_U16 (Integer (H.Ec)));
      for I in Codes'Range loop
         Put_Mantissa (Buf, Pos, Codes (I));
         Pos := Pos + 4;
      end loop;
      Seal (Buf, Size);
      Last := Buf'First + Size - 1;
   end Encode_Book;

   procedure Read_Book_Header
     (Buf : Stream_Element_Array; H : out Book_Info; S : out Status)
   is
      K, D : Unsigned_32;
      Ex   : Integer;
   begin
      H := (others => <>);
      if Buf'Length < Book_Header + Trailer_Bytes then
         S := (if Magic_Mismatch (Buf, Book_Magic) < 4
               then (Bad_Magic, 0) else (Bad_Length, 0));
         return;
      elsif Magic_Mismatch (Buf, Book_Magic) < 4 then
         S := (Bad_Magic, Magic_Mismatch (Buf, Book_Magic));
         return;
      elsif Get_U16 (Buf, Buf'First + 4) /= Format_Version then
         S := (Bad_Version, 4);
         return;
      elsif Get_U16 (Buf, Buf'First + 6) /= 0 then
         S := (Bad_Flags, 6);
         return;
      elsif Get_U16 (Buf, Buf'First + 34) /= 0 then
         S := (Bad_Flags, 34);
         return;
      end if;
      K := Get_U32 (Buf, Buf'First + 24);
      D := Get_U32 (Buf, Buf'First + 28);
      if K not in 1 .. Max_Codes then
         S := (Bad_Size, 24);
         return;
      elsif D not in 1 .. Max_Dim then
         S := (Bad_Size, 28);
         return;
      end if;
      for I in H.Tag'Range loop
         H.Tag (I) := Character'Val (Buf (Buf'First + 7
                                          + Stream_Element_Offset (I)));
      end loop;
      H.K := Code_Count (K);
      H.Dim := Dim_Count (D);
      if not Valid_Book_Shape (H) then
         S := (Bad_Size, 24);
         return;
      end if;
      Ex := From_U16 (Get_U16 (Buf, Buf'First + 32));
      if Ex not in -Exponent_Bound .. Exponent_Bound then
         S := (Bad_Exponent, 32);
         return;
      end if;
      H.Ec := Exponent (Ex);
      if Buf'Length /= Book_Size (H.K, H.Dim) then
         S := (Bad_Length, 0);
         return;
      end if;
      S := (Ok, 0);
   end Read_Book_Header;

   procedure Decode_Book
     (Buf : Stream_Element_Array; H : Book_Info;
      Codes : out Mantissa_Array; S : out Status)
   is
      pragma Unreferenced (H);  --  used by the precondition only
      Pos : Stream_Element_Offset := Buf'First + Book_Header;
      V   : Long_Long_Integer;
   begin
      Codes := [others => 0];
      if not Sealed_Ok (Buf) then
         S := (Bad_Checksum, 0);
         return;
      end if;
      for I in 0 .. Codes'Length - 1 loop
         V := From_U32 (Get_U32 (Buf, Pos));
         if abs V > Mantissa_Bound then
            S := (Bad_Mantissa, I);
            return;
         end if;
         Codes (Codes'First + I) := Mantissa (V);
         Pos := Pos + 4;
      end loop;
      S := (Ok, 0);
   end Decode_Book;

   ------------------------------------------------------------------
   procedure Put_Sym_Header
     (H : Sym_Info; Buf : in out Stream_Element_Array)
   is
   begin
      Put_Magic (Buf, Sym_Magic);
      Put_U16 (Buf, Buf'First + 4, Format_Version);
      Put_U16 (Buf, Buf'First + 6, (case H.Kind is when VQ => 1,
                                                    when FSQ => 2));
      Put_U32 (Buf, Buf'First + 8, Unsigned_32 (H.Steps));
      Put_U32 (Buf, Buf'First + 12, Unsigned_32 (H.Dim));
      Put_U32 (Buf, Buf'First + 16, H.Book_Id);
      Put_U32 (Buf, Buf'First + 20, Unsigned_32 (H.K));
      Put_U16 (Buf, Buf'First + 24, To_U16 (Integer (H.Er)));
      Put_Mantissa (Buf, Buf'First + 28, H.Rm);
   end Put_Sym_Header;

   procedure Encode_VQ
     (H : Sym_Info; Symbols : Symbol_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   is
      Size : constant Stream_Element_Count := Sym_Size (H);
      Pos  : Stream_Element_Offset := Buf'First + Sym_Header;
   begin
      Buf (Buf'First .. Buf'First + Size - 1) := [others => 0];
      Put_Sym_Header (H, Buf);
      for I in Symbols'Range loop
         Put_U16 (Buf, Pos, Unsigned_16 (Symbols (I)));
         Pos := Pos + 2;
      end loop;
      Seal (Buf, Size);
      Last := Buf'First + Size - 1;
   end Encode_VQ;

   procedure Encode_FSQ
     (H : Sym_Info; Levels : Level_Count_Array; Idx : Level_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   is
      Size : constant Stream_Element_Count := Sym_Size (H);
      Pos  : Stream_Element_Offset := Buf'First + Sym_Header;
   begin
      Buf (Buf'First .. Buf'First + Size - 1) := [others => 0];
      Put_Sym_Header (H, Buf);
      for L of Levels loop
         Buf (Pos) := Stream_Element (L - 1);
         Pos := Pos + 1;
      end loop;
      for X of Idx loop
         Buf (Pos) := Stream_Element (X);
         Pos := Pos + 1;
      end loop;
      Seal (Buf, Size);
      Last := Buf'First + Size - 1;
   end Encode_FSQ;

   procedure Read_Sym_Header
     (Buf : Stream_Element_Array; H : out Sym_Info; S : out Status)
   is
      Kind      : Unsigned_16;
      St, D, K  : Unsigned_32;
      Ex        : Integer;
      Rm        : Long_Long_Integer;
   begin
      H := (others => <>);
      if Buf'Length < Sym_Header + Trailer_Bytes then
         S := (if Magic_Mismatch (Buf, Sym_Magic) < 4
               then (Bad_Magic, 0) else (Bad_Length, 0));
         return;
      elsif Magic_Mismatch (Buf, Sym_Magic) < 4 then
         S := (Bad_Magic, Magic_Mismatch (Buf, Sym_Magic));
         return;
      elsif Get_U16 (Buf, Buf'First + 4) /= Format_Version then
         S := (Bad_Version, 4);
         return;
      elsif Get_U16 (Buf, Buf'First + 26) /= 0 then
         S := (Bad_Flags, 26);
         return;
      end if;
      Kind := Get_U16 (Buf, Buf'First + 6);
      if Kind not in 1 .. 2 then
         S := (Bad_Kind, 6);
         return;
      end if;
      H.Kind := (if Kind = 1 then VQ else FSQ);
      St := Get_U32 (Buf, Buf'First + 8);
      D := Get_U32 (Buf, Buf'First + 12);
      K := Get_U32 (Buf, Buf'First + 20);
      if St not in 1 .. Max_Steps then
         S := (Bad_Size, 8);
         return;
      elsif D not in 1 .. Max_Dim then
         S := (Bad_Size, 12);
         return;
      elsif K > Max_Codes then
         S := (Bad_Size, 20);
         return;
      end if;
      H.Steps := Step_Count (St);
      H.Dim := Dim_Count (D);
      H.K := Code_Count (K);
      H.Book_Id := Get_U32 (Buf, Buf'First + 16);
      Ex := From_U16 (Get_U16 (Buf, Buf'First + 24));
      if Ex not in -Exponent_Bound .. Exponent_Bound then
         S := (Bad_Exponent, 24);
         return;
      end if;
      H.Er := Exponent (Ex);
      Rm := From_U32 (Get_U32 (Buf, Buf'First + 28));
      if abs Rm > Mantissa_Bound then
         S := (Bad_Range, 28);
         return;
      end if;
      H.Rm := Mantissa (Rm);
      if not Valid_Sym_Shape (H) then
         S := ((if H.Kind = VQ and then H.K = 0 then Bad_Size
                else Bad_Range), 20);
         return;
      end if;
      if Buf'Length /= Sym_Size (H) then
         S := (Bad_Length, 0);
         return;
      end if;
      S := (Ok, 0);
   end Read_Sym_Header;

   procedure Decode_VQ
     (Buf : Stream_Element_Array; H : Sym_Info;
      Symbols : out Symbol_Array; S : out Status)
   is
      Pos : Stream_Element_Offset := Buf'First + Sym_Header;
      V   : Unsigned_16;
   begin
      Symbols := [others => 0];
      if not Sealed_Ok (Buf) then
         S := (Bad_Checksum, 0);
         return;
      end if;
      for I in 0 .. Symbols'Length - 1 loop
         V := Get_U16 (Buf, Pos);
         if Natural (V) >= H.K then
            Symbols := [others => 0];
            S := (Bad_Symbol, I);
            return;
         end if;
         Symbols (Symbols'First + I) := Symbol (V);
         Pos := Pos + 2;
      end loop;
      S := (Ok, 0);
   end Decode_VQ;

   procedure Decode_FSQ
     (Buf : Stream_Element_Array; H : Sym_Info;
      Levels : out Level_Count_Array; Idx : out Level_Array; S : out Status)
   is
      Pos : Stream_Element_Offset := Buf'First + Sym_Header;
      B   : Stream_Element;
   begin
      Levels := [others => 2];
      Idx := [others => 0];
      if not Sealed_Ok (Buf) then
         S := (Bad_Checksum, 0);
         return;
      end if;
      for D in Levels'Range loop
         B := Buf (Pos);
         if B = 0 then
            S := (Bad_Range, D);
            return;
         end if;
         Levels (D) := Level_Count (Natural (B) + 1);
         Pos := Pos + 1;
      end loop;
      for I in Idx'Range loop
         B := Buf (Pos);
         if Natural (B) >= Levels (I mod H.Dim) then
            S := (Bad_Symbol, I);
            return;
         end if;
         Idx (I) := Level_Index (B);
         Pos := Pos + 1;
      end loop;
      S := (Ok, 0);
   end Decode_FSQ;

end Neuralese.Book_Files;
