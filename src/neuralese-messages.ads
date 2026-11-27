--  Neuralese.Messages: the NLSE v1 byte format for latent messages
--  (a sequence of steps, each one vector with its own exponent).
--  Layout (little-endian) is documented in docs/FORMAT.md:
--    0  magic "NLSE"         4 bytes
--    4  format version = 1   u16
--    6  flags = 0            u16
--    8  model tag            16 bytes, NUL padded
--   24  layer                u32
--   28  dim                  u32 (1 .. Max_Dim)
--   32  steps                u32 (1 .. Max_Steps)
--   36  per step: exponent i16, then dim mantissas i32
--  end  CRC-32 (IEEE 802.3) of all preceding bytes, u32

with Ada.Streams;      use Ada.Streams;
with Interfaces;
with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.Messages
  with Pure
is

   Format_Version : constant := 1;
   Header_Bytes   : constant := 36;
   Trailer_Bytes  : constant := 4;

   subtype Tag_String is String (1 .. 16);

   type Header is record
      Tag   : Tag_String := [others => Character'Val (0)];
      Layer : Interfaces.Unsigned_32 := 0;
      Dim   : Dim_Count  := 0;
      Steps : Step_Count := 0;
   end record;

   function Message_Size (Dim : Dim_Count; Steps : Step_Count)
     return Stream_Element_Count
   is (Header_Bytes
       + Stream_Element_Count (Steps) * (2 + 4 * Stream_Element_Count (Dim))
       + Trailer_Bytes);

   function Valid_Shape (H : Header) return Boolean is
     (H.Dim >= 1 and then H.Steps >= 1);

   function CRC32 (Data : Stream_Element_Array) return Interfaces.Unsigned_32;

   procedure Encode
     (H     : Header;
      Exps  : Exponent_Array;
      Store : Mantissa_Array;
      Buf   : out Stream_Element_Array;
      Last  : out Stream_Element_Offset)
   with
     Pre  => Valid_Shape (H)
             and then Exps'Length = H.Steps
             and then Store'Length = H.Steps * H.Dim
             and then Buf'Length >= Message_Size (H.Dim, H.Steps)
             and then Buf'First >= 0,
     Post => Last = Buf'First + Message_Size (H.Dim, H.Steps) - 1;

   --  Checks magic, version, flags, dim and steps, and that Buf'Length is
   --  exactly the size the header implies. Does not check the CRC.
   procedure Read_Header
     (Buf : Stream_Element_Array; H : out Header; S : out Status)
   with
     Pre  => Buf'First >= 0,
     Post => (if S.Code = Ok then
                Valid_Shape (H)
                and then Buf'Length = Message_Size (H.Dim, H.Steps)
              else S.Code in Bad_Magic | Bad_Version | Bad_Flags
                             | Bad_Size | Bad_Length);

   --  Checks the CRC, then every exponent and mantissa range.
   --  S.Index is the step (Bad_Exponent) or flat element (Bad_Mantissa).
   procedure Decode
     (Buf   : Stream_Element_Array;
      H     : Header;
      Exps  : out Exponent_Array;
      Store : out Mantissa_Array;
      S     : out Status)
   with
     Pre  => Valid_Shape (H)
             and then Buf'First >= 0
             and then Buf'Length = Message_Size (H.Dim, H.Steps)
             and then Exps'Length = H.Steps
             and then Store'Length = H.Steps * H.Dim,
     Post => S.Code in Ok | Bad_Checksum | Bad_Exponent | Bad_Mantissa;

end Neuralese.Messages;
