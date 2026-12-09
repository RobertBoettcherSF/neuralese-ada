--  Neuralese.Bytes: little-endian fields and CRC-32 for the file formats.

with Ada.Streams; use Ada.Streams;
with Interfaces;  use Interfaces;

package Neuralese.Bytes
  with Pure
is

   --  CRC-32 (IEEE 802.3, the zlib crc32), bitwise.
   function CRC32 (Data : Stream_Element_Array) return Unsigned_32;

   --  The same CRC in pieces, for files read in blocks:
   --  CRC32 (A & B) = CRC32_Final (CRC32_Update (CRC32_Update
   --                    (CRC32_Start, A), B)).
   CRC32_Start : constant Unsigned_32 := 16#FFFF_FFFF#;

   function CRC32_Update (C : Unsigned_32; Data : Stream_Element_Array)
     return Unsigned_32;

   function CRC32_Final (C : Unsigned_32) return Unsigned_32 is (not C);

   procedure Put_U16
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      V : Unsigned_16)
   with Pre => At_Pos in Buf'Range and then At_Pos + 1 in Buf'Range;

   procedure Put_U32
     (Buf : in out Stream_Element_Array; At_Pos : Stream_Element_Offset;
      V : Unsigned_32)
   with Pre => At_Pos in Buf'Range and then At_Pos + 3 in Buf'Range;

   function Get_U16
     (Buf : Stream_Element_Array; At_Pos : Stream_Element_Offset)
      return Unsigned_16
   with Pre => At_Pos in Buf'Range and then At_Pos + 1 in Buf'Range;

   function Get_U32
     (Buf : Stream_Element_Array; At_Pos : Stream_Element_Offset)
      return Unsigned_32
   with Pre => At_Pos in Buf'Range and then At_Pos + 3 in Buf'Range;

   --  Two's complement views.
   function To_U16 (V : Integer) return Unsigned_16 is
     (Unsigned_16 (if V < 0 then V + 2 ** 16 else V))
   with Pre => V in -(2 ** 15) .. 2 ** 15 - 1;

   function To_U32 (V : Long_Long_Integer) return Unsigned_32 is
     (Unsigned_32 (if V < 0 then V + 2 ** 32 else V))
   with Pre => V in -(2 ** 31) .. 2 ** 31 - 1;

   function From_U16 (V : Unsigned_16) return Integer is
     (if V >= 2 ** 15 then Integer (V) - 2 ** 16 else Integer (V));

   function From_U32 (V : Unsigned_32) return Long_Long_Integer is
     (if V >= 2 ** 31 then Long_Long_Integer (V) - 2 ** 32
      else Long_Long_Integer (V));

   --  Does Buf start with the 4-character Magic? (position of first mismatch
   --  in Mismatch, or 4 when it matches)
   function Magic_Mismatch (Buf : Stream_Element_Array; Magic : String)
     return Natural
   with Pre => Magic'Length = 4,
        Post => Magic_Mismatch'Result <= 4;

end Neuralese.Bytes;
