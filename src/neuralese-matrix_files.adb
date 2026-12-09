with Neuralese.Bytes; use Neuralese.Bytes;

package body Neuralese.Matrix_Files is

   use Interfaces;

   Magic : constant String (1 .. 4) := "NLMX";

   Kind_Code : constant array (Mx_Kind) of Unsigned_16 :=
     [Translator => 1, Probe => 2, SAE => 3];

   procedure Encode_Header (H : Mx_Info; Buf : out Stream_Element_Array) is
      B : constant Stream_Element_Offset := Buf'First;
      F : Unsigned_16 := 0;
   begin
      Buf := [others => 0];
      for I in 0 .. 3 loop
         Buf (B + Stream_Element_Offset (I)) :=
           Character'Pos (Magic (1 + I));
      end loop;
      Put_U16 (Buf, B + 4, Format_Version);
      Put_U16 (Buf, B + 6, Kind_Code (H.Kind));
      for I in 0 .. 15 loop
         Buf (B + 8 + Stream_Element_Offset (I)) := Character'Pos (H.Tag (1 + I));
      end loop;
      Put_U32 (Buf, B + 24, Unsigned_32 (H.Rows));
      Put_U32 (Buf, B + 28, Unsigned_32 (H.Cols));
      if H.Has_Bias then
         F := F or 1;
      end if;
      if H.Has_Pre then
         F := F or 2;
      end if;
      Put_U16 (Buf, B + 32, F);
      Put_U16 (Buf, B + 34, Unsigned_16 (Trainer_Kind'Pos (H.Trainer)));
      Put_U32 (Buf, B + 36, Unsigned_32 (H.Seed and 16#FFFF_FFFF#));
      Put_U32 (Buf, B + 40, Unsigned_32 (Shift_Right (H.Seed, 32)));
      Put_U32 (Buf, B + 44, Unsigned_32 (H.Names_Bytes));
      Put_U32 (Buf, B + 48, 0);
   end Encode_Header;

   procedure Read_Header
     (Buf : Stream_Element_Array; File_Bytes : Size;
      H : out Mx_Info; S : out Status)
   is
      B     : constant Stream_Element_Offset := Buf'First;
      K, F, T : Unsigned_16;
      Rows, Cols, NB : Unsigned_32;
   begin
      H := (others => <>);
      S := (Code => Ok, Index => 0);
      if Magic_Mismatch (Buf, Magic) < 4 then
         S := (Code => Bad_Magic, Index => Magic_Mismatch (Buf, Magic));
         return;
      end if;
      if Get_U16 (Buf, B + 4) /= Format_Version then
         S := (Code => Bad_Version, Index => 4);
         return;
      end if;
      K := Get_U16 (Buf, B + 6);
      if K not in 1 .. 3 then
         S := (Code => Bad_Kind, Index => 6);
         return;
      end if;
      H.Kind := (case K is when 1 => Translator, when 2 => Probe,
                           when others => SAE);
      for I in 0 .. 15 loop
         H.Tag (1 + I) := Character'Val (Buf (B + 8 + Stream_Element_Offset (I)));
      end loop;
      F := Get_U16 (Buf, B + 32);
      T := Get_U16 (Buf, B + 34);
      if (F and not 3) /= 0 then
         S := (Code => Bad_Flags, Index => 32);
         return;
      end if;
      if T > 2 then
         S := (Code => Bad_Flags, Index => 34);
         return;
      end if;
      if Get_U32 (Buf, B + 48) /= 0 then
         S := (Code => Bad_Flags, Index => 48);
         return;
      end if;
      H.Has_Bias := (F and 1) /= 0;
      H.Has_Pre := (F and 2) /= 0;
      H.Trainer := Trainer_Kind'Val (Natural (T));
      H.Seed := Unsigned_64 (Get_U32 (Buf, B + 36))
                or Shift_Left (Unsigned_64 (Get_U32 (Buf, B + 40)), 32);
      Rows := Get_U32 (Buf, B + 24);
      Cols := Get_U32 (Buf, B + 28);
      NB := Get_U32 (Buf, B + 44);
      if Rows < 1 or else Rows > Max_Vocab then
         S := (Code => Bad_Size, Index => 24);
         return;
      end if;
      if Cols < 1 or else Cols > Max_Dim then
         S := (Code => Bad_Size, Index => 28);
         return;
      end if;
      if NB > Max_Names_Bytes then
         S := (Code => Bad_Size, Index => 44);
         return;
      end if;
      H.Rows := Natural (Rows);
      H.Cols := Natural (Cols);
      H.Names_Bytes := Natural (NB);
      if not Valid_Shape (H) then
         S := (Code => Bad_Size, Index => 6);
         return;
      end if;
      if File_Size (H) /= File_Bytes then
         S := (Code => Bad_Length,
               Index => Natural (Size'Min (File_Bytes, Size (Natural'Last))));
         return;
      end if;
   end Read_Header;

   procedure Encode_Vec
     (M : Mantissa_Array; E : Exponent; Buf : out Stream_Element_Array)
   is
      P : Stream_Element_Offset := Buf'First + 2;
   begin
      Put_U16 (Buf, Buf'First, To_U16 (Integer (E)));
      for I in M'Range loop
         Put_U32 (Buf, P, To_U32 (Long_Long_Integer (M (I))));
         P := P + 4;
      end loop;
   end Encode_Vec;

   procedure Decode_Vec
     (Buf : Stream_Element_Array; M : out Mantissa_Array; E : out Exponent;
      S : out Status)
   is
      P  : Stream_Element_Offset := Buf'First + 2;
      EV : constant Integer := From_U16 (Get_U16 (Buf, Buf'First));
      V  : Long_Long_Integer;
   begin
      M := [others => 0];
      E := 0;
      S := (Code => Ok, Index => 0);
      if EV not in Integer (Exponent'First) .. Integer (Exponent'Last) then
         S := (Code => Bad_Exponent, Index => 0);
         return;
      end if;
      E := Exponent (EV);
      for I in 0 .. M'Length - 1 loop
         V := From_U32 (Get_U32 (Buf, P));
         if abs V > Mantissa_Bound then
            M := [others => 0];
            S := (Code => Bad_Mantissa, Index => I);
            return;
         end if;
         M (M'First + I) := Mantissa (V);
         P := P + 4;
      end loop;
   end Decode_Vec;

end Neuralese.Matrix_Files;
