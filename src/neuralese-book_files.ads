--  Neuralese.Book_Files: byte formats for codebooks (NLCB v1) and
--  symbol streams (NLSY v1). Little-endian; see docs/FORMAT.md.
--
--  NLCB:  0 magic "NLCB" | 4 version u16 = 1 | 6 flags u16 = 0
--         8 tag 16 bytes | 24 K u32 | 28 dim u32 | 32 exponent i16
--        34 reserved u16 = 0 | 36 K * dim mantissas i32 | CRC-32 u32
--  NLSY:  0 magic "NLSY" | 4 version u16 = 1 | 6 kind u16 (1 VQ, 2 FSQ)
--         8 steps u32 | 12 dim u32 | 16 codebook id u32 (VQ; else 0)
--        20 K u32 (VQ; else 0) | 24 range exponent i16 (FSQ; else 0)
--        26 reserved u16 = 0 | 28 range mantissa i32 (FSQ; else 0)
--        32 VQ: steps symbols u16
--           FSQ: dim bytes (levels - 1), then steps * dim level bytes
--       end CRC-32 u32 of all preceding bytes
--  The codebook id is the CRC-32 trailer of the NLCB file, so decode
--  can refuse a symbol file made with a different codebook.

with Ada.Streams;        use Ada.Streams;
with Interfaces;          use type Interfaces.Unsigned_32;
with Neuralese.Scaled;   use Neuralese.Scaled;
with Neuralese.Codebook; use Neuralese.Codebook;
with Neuralese.FSQ;      use Neuralese.FSQ;

package Neuralese.Book_Files
  with Pure
is

   Format_Version : constant := 1;
   Book_Header    : constant := 36;
   Sym_Header     : constant := 32;
   Trailer_Bytes  : constant := 4;

   subtype Tag_String is String (1 .. 16);

   type Book_Info is record
      Tag : Tag_String := [others => Character'Val (0)];
      K   : Code_Count := 0;
      Dim : Dim_Count  := 0;
      Ec  : Exponent   := 0;
   end record;

   function Valid_Book_Shape (H : Book_Info) return Boolean is
     (H.K >= 1 and then H.Dim >= 1
      and then Long_Long_Integer (H.K) * Long_Long_Integer (H.Dim)
               <= Long_Long_Integer (Natural'Last) / 4);

   function Book_Size (K : Code_Count; Dim : Dim_Count)
     return Stream_Element_Count
   is (Book_Header + 4 * Stream_Element_Count (K) * Stream_Element_Count (Dim)
       + Trailer_Bytes);

   procedure Encode_Book
     (H : Book_Info; Codes : Mantissa_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   with
     Pre  => Valid_Book_Shape (H) and then Codes'Length = H.K * H.Dim
             and then Buf'First >= 0
             and then Buf'Length >= Book_Size (H.K, H.Dim),
     Post => Last = Buf'First + Book_Size (H.K, H.Dim) - 1;

   --  Magic, version, flags, sizes, reserved field and exact length.
   procedure Read_Book_Header
     (Buf : Stream_Element_Array; H : out Book_Info; S : out Status)
   with
     Pre  => Buf'First >= 0,
     Post => (if S.Code = Ok then Valid_Book_Shape (H)
                and then Buf'Length = Book_Size (H.K, H.Dim)
              else S.Code in Bad_Magic | Bad_Version | Bad_Flags | Bad_Size
                             | Bad_Length | Bad_Exponent);

   --  CRC, then every mantissa range (S.Index = flat element).
   procedure Decode_Book
     (Buf : Stream_Element_Array; H : Book_Info;
      Codes : out Mantissa_Array; S : out Status)
   with
     Pre  => Valid_Book_Shape (H) and then Buf'First >= 0
             and then Buf'Length = Book_Size (H.K, H.Dim)
             and then Codes'Length = H.K * H.Dim,
     Post => S.Code in Ok | Bad_Checksum | Bad_Mantissa;

   --  The CRC-32 trailer of a whole NLCB (or NLSY) file.
   function Trailer (Buf : Stream_Element_Array) return Interfaces.Unsigned_32
   with Pre => Buf'Length >= Trailer_Bytes and then Buf'First >= 0
               and then Buf'Last < Stream_Element_Offset'Last;

   type Sym_Kind is (VQ, FSQ);

   type Sym_Info is record
      Kind    : Sym_Kind   := VQ;
      Steps   : Step_Count := 0;
      Dim     : Dim_Count  := 0;
      Book_Id : Interfaces.Unsigned_32 := 0;   --  VQ
      K       : Code_Count := 0;               --  VQ
      Rm      : Mantissa   := 0;               --  FSQ
      Er      : Exponent   := 0;               --  FSQ
   end record;

   function Valid_Sym_Shape (H : Sym_Info) return Boolean is
     (H.Steps >= 1 and then H.Dim >= 1
      and then (case H.Kind is
                  when VQ  => H.K >= 1 and then H.Rm = 0 and then H.Er = 0,
                  when FSQ => H.K = 0 and then H.Rm > 0
                              and then H.Book_Id = 0));

   function Sym_Size (H : Sym_Info) return Stream_Element_Count is
     (Sym_Header
      + (case H.Kind is
           when VQ  => 2 * Stream_Element_Count (H.Steps),
           when FSQ => Stream_Element_Count (H.Dim)
                       * (1 + Stream_Element_Count (H.Steps)))
      + Trailer_Bytes);

   procedure Encode_VQ
     (H : Sym_Info; Symbols : Symbol_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   with
     Pre  => H.Kind = VQ and then Valid_Sym_Shape (H)
             and then Symbols'Length = H.Steps and then Buf'First >= 0
             and then Buf'Length >= Sym_Size (H),
     Post => Last = Buf'First + Sym_Size (H) - 1;

   procedure Encode_FSQ
     (H : Sym_Info; Levels : Level_Count_Array; Idx : Level_Array;
      Buf : out Stream_Element_Array; Last : out Stream_Element_Offset)
   with
     Pre  => H.Kind = FSQ and then Valid_Sym_Shape (H)
             and then Levels'Length = H.Dim
             and then Idx'Length = H.Steps * H.Dim and then Buf'First >= 0
             and then Buf'Length >= Sym_Size (H),
     Post => Last = Buf'First + Sym_Size (H) - 1;

   procedure Read_Sym_Header
     (Buf : Stream_Element_Array; H : out Sym_Info; S : out Status)
   with
     Pre  => Buf'First >= 0,
     Post => (if S.Code = Ok then Valid_Sym_Shape (H)
                and then Buf'Length = Sym_Size (H)
              else S.Code in Bad_Magic | Bad_Version | Bad_Kind | Bad_Size
                             | Bad_Length | Bad_Flags | Bad_Range
                             | Bad_Exponent);

   --  CRC, then every symbol below K (Bad_Symbol, S.Index = step).
   procedure Decode_VQ
     (Buf : Stream_Element_Array; H : Sym_Info;
      Symbols : out Symbol_Array; S : out Status)
   with
     Pre  => H.Kind = VQ and then Valid_Sym_Shape (H)
             and then Buf'First >= 0 and then Buf'Length = Sym_Size (H)
             and then Symbols'Length = H.Steps,
     Post => (if S.Code = Ok then
                (for all X of Symbols => Natural (X) < H.K)
              else S.Code in Bad_Checksum | Bad_Symbol);

   --  CRC, levels >= 2 (Bad_Range), every index below its level
   --  (Bad_Symbol, S.Index = flat element).
   procedure Decode_FSQ
     (Buf : Stream_Element_Array; H : Sym_Info;
      Levels : out Level_Count_Array; Idx : out Level_Array; S : out Status)
   with
     Pre  => H.Kind = FSQ and then Valid_Sym_Shape (H)
             and then Buf'First >= 0 and then Buf'Length = Sym_Size (H)
             and then Levels'Length = H.Dim and then Levels'First = 0
             and then Idx'Length = H.Steps * H.Dim and then Idx'First = 0,
     Post => S.Code in Ok | Bad_Checksum | Bad_Range | Bad_Symbol;

end Neuralese.Book_Files;
