package body Neuralese.Messages is

   use Interfaces;

   function CRC32 (Data : Stream_Element_Array) return Unsigned_32 is
      C : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for I in Data'Range loop
         C := C xor Unsigned_32 (Data (I));
         for Bit in 1 .. 8 loop
            if (C and 1) = 1 then
               C := Shift_Right (C, 1) xor 16#EDB8_8320#;
            else
               C := Shift_Right (C, 1);
            end if;
         end loop;
      end loop;
      return not C;
   end CRC32;

   procedure Put_U32
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      V : Unsigned_32)
   is
   begin
      for K in 0 .. 3 loop
         Buf (At_Pos + Stream_Element_Offset (K)) :=
           Stream_Element (Shift_Right (V, 8 * K) and 16#FF#);
      end loop;
   end Put_U32;

   procedure Put_U16
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      V : Unsigned_16)
   is
   begin
      Buf (At_Pos) := Stream_Element (V and 16#FF#);
      Buf (At_Pos + 1) := Stream_Element (Shift_Right (V, 8));
   end Put_U16;

   function Get_U32
     (Buf : Stream_Element_Array; At_Pos : Stream_Element_Offset)
      return Unsigned_32
   is
      V : Unsigned_32 := 0;
   begin
      for K in reverse 0 .. 3 loop
         V := Shift_Left (V, 8)
              or Unsigned_32 (Buf (At_Pos + Stream_Element_Offset (K)));
      end loop;
      return V;
   end Get_U32;

   function Get_U16
     (Buf : Stream_Element_Array; At_Pos : Stream_Element_Offset)
      return Unsigned_16
   is (Unsigned_16 (Buf (At_Pos))
       or Shift_Left (Unsigned_16 (Buf (At_Pos + 1)), 8));

   Magic : constant String := "NLSE";

   procedure Encode
     (H     : Header;
      Exps  : Exponent_Array;
      Store : Mantissa_Array;
      Buf   : out Stream_Element_Array;
      Last  : out Stream_Element_Offset)
   is
      Size : constant Stream_Element_Count := Message_Size (H.Dim, H.Steps);
      Pos  : Stream_Element_Offset := Buf'First;
      Ex   : Integer;
      Mt   : Long_Long_Integer;
   begin
      Buf (Buf'First .. Buf'First + Size - 1) := [others => 0];
      for K in Magic'Range loop
         Buf (Pos) := Character'Pos (Magic (K));
         Pos := Pos + 1;
      end loop;
      Put_U16 (Buf, Buf'First + 4, Format_Version);
      Put_U16 (Buf, Buf'First + 6, 0);
      for K in H.Tag'Range loop
         Buf (Buf'First + 7 + Stream_Element_Offset (K)) :=
           Character'Pos (H.Tag (K));
      end loop;
      Put_U32 (Buf, Buf'First + 24, H.Layer);
      Put_U32 (Buf, Buf'First + 28, Unsigned_32 (H.Dim));
      Put_U32 (Buf, Buf'First + 32, Unsigned_32 (H.Steps));
      Pos := Buf'First + Header_Bytes;
      for St in 0 .. H.Steps - 1 loop
         Ex := Integer (Exps (Exps'First + St));
         Put_U16 (Buf, Pos,
                  Unsigned_16 (if Ex < 0 then Ex + 2 ** 16 else Ex));
         Pos := Pos + 2;
         for D in 0 .. H.Dim - 1 loop
            Mt := Long_Long_Integer (Store (Store'First + St * H.Dim + D));
            Put_U32 (Buf, Pos,
                     Unsigned_32 (if Mt < 0 then Mt + 2 ** 32 else Mt));
            Pos := Pos + 4;
         end loop;
      end loop;
      Put_U32 (Buf, Pos, CRC32 (Buf (Buf'First .. Pos - 1)));
      Last := Buf'First + Size - 1;
   end Encode;

   procedure Read_Header
     (Buf : Stream_Element_Array; H : out Header; S : out Status)
   is
      Dim, Steps : Unsigned_32;
   begin
      H := (others => <>);
      if Buf'Length < Header_Bytes + Trailer_Bytes then
         S := (Code => (if Buf'Length >= 4 then Bad_Length else Bad_Magic),
               Index => 0);
         --  Too short to hold a header: report the magic when it is wrong.
         for K in 0 .. Integer'Min (4, Integer (Buf'Length)) - 1 loop
            if Buf (Buf'First + Stream_Element_Offset (K))
              /= Character'Pos (Magic (Magic'First + K))
            then
               S := (Code => Bad_Magic, Index => K);
               return;
            end if;
         end loop;
         return;
      end if;
      for K in 0 .. 3 loop
         if Buf (Buf'First + Stream_Element_Offset (K))
           /= Character'Pos (Magic (Magic'First + K))
         then
            S := (Code => Bad_Magic, Index => K);
            return;
         end if;
      end loop;
      if Get_U16 (Buf, Buf'First + 4) /= Format_Version then
         S := (Code => Bad_Version, Index => 4);
         return;
      end if;
      if Get_U16 (Buf, Buf'First + 6) /= 0 then
         S := (Code => Bad_Flags, Index => 6);
         return;
      end if;
      Dim := Get_U32 (Buf, Buf'First + 28);
      Steps := Get_U32 (Buf, Buf'First + 32);
      if Dim < 1 or else Dim > Max_Dim then
         S := (Code => Bad_Size, Index => 28);
         return;
      end if;
      if Steps < 1 or else Steps > Max_Steps then
         S := (Code => Bad_Size, Index => 32);
         return;
      end if;
      for K in H.Tag'Range loop
         H.Tag (K) :=
           Character'Val (Buf (Buf'First + 7 + Stream_Element_Offset (K)));
      end loop;
      H.Layer := Get_U32 (Buf, Buf'First + 24);
      H.Dim := Dim_Count (Dim);
      H.Steps := Step_Count (Steps);
      if Buf'Length /= Message_Size (H.Dim, H.Steps) then
         S := (Code => Bad_Length, Index => Natural'Min
                 (Natural'Last, Natural (Message_Size (H.Dim, H.Steps))));
         return;
      end if;
      S := (Code => Ok, Index => 0);
   end Read_Header;

   procedure Decode
     (Buf   : Stream_Element_Array;
      H     : Header;
      Exps  : out Exponent_Array;
      Store : out Mantissa_Array;
      S     : out Status)
   is
      Crc_Pos : constant Stream_Element_Offset := Buf'Last - 3;
      Pos     : Stream_Element_Offset := Buf'First + Header_Bytes;
      Ex      : Integer;
      Mt      : Long_Long_Integer;
      Flat    : Natural;
   begin
      Exps := [others => 0];
      Store := [others => 0];
      if CRC32 (Buf (Buf'First .. Crc_Pos - 1)) /= Get_U32 (Buf, Crc_Pos) then
         S := (Code => Bad_Checksum, Index => Natural (Crc_Pos - Buf'First));
         return;
      end if;
      for St in 0 .. H.Steps - 1 loop
         Ex := Integer (Get_U16 (Buf, Pos));
         if Ex >= 2 ** 15 then
            Ex := Ex - 2 ** 16;
         end if;
         if Ex not in Integer (Exponent'First) .. Integer (Exponent'Last) then
            S := (Code => Bad_Exponent, Index => St);
            return;
         end if;
         Exps (Exps'First + St) := Exponent (Ex);
         Pos := Pos + 2;
         for D in 0 .. H.Dim - 1 loop
            Flat := St * H.Dim + D;
            Mt := Long_Long_Integer (Get_U32 (Buf, Pos));
            if Mt >= 2 ** 31 then
               Mt := Mt - 2 ** 32;
            end if;
            if abs Mt > Mantissa_Bound then
               S := (Code => Bad_Mantissa, Index => Flat);
               return;
            end if;
            Store (Store'First + Flat) := Mantissa (Mt);
            Pos := Pos + 4;
         end loop;
      end loop;
      S := (Code => Ok, Index => 0);
   end Decode;

end Neuralese.Messages;
