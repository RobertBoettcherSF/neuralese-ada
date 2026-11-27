package body Neuralese.Bytes is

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

   procedure Put_U16
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      V : Unsigned_16)
   is
   begin
      Buf (At_Pos) := Stream_Element (V and 16#FF#);
      Buf (At_Pos + 1) := Stream_Element (Shift_Right (V, 8));
   end Put_U16;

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

   function Get_U16
     (Buf : Stream_Element_Array; At_Pos : Stream_Element_Offset)
      return Unsigned_16
   is (Unsigned_16 (Buf (At_Pos))
       or Shift_Left (Unsigned_16 (Buf (At_Pos + 1)), 8));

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

   function Magic_Mismatch (Buf : Stream_Element_Array; Magic : String)
     return Natural
   is
   begin
      for K in 0 .. 3 loop
         if K >= Buf'Length
           or else Buf (Buf'First + Stream_Element_Offset (K))
                   /= Character'Pos (Magic (Magic'First + K))
         then
            return K;
         end if;
      end loop;
      return 4;
   end Magic_Mismatch;

end Neuralese.Bytes;
