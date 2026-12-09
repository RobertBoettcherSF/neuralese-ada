--  Neuralese.Matrix_Files: the NLMX v1 byte format (item 5) for weight
--  matrices: Tuned Lens translators, linear probes and sparse-autoencoder
--  encoders. Little-endian; see docs/FORMAT.md.
--
--   0 magic "NLMX" | 4 version u16 = 1 | 6 kind u16 (1 translator,
--     2 probe, 3 sae) | 8 tag 16 bytes | 24 rows u32 | 28 cols u32
--  32 flags u16 (bit 0 bias, bit 1 pre-bias) | 34 trainer u16 (0 imported,
--     1 class mean, 2 hinge SVM) | 36 seed u64 | 44 names bytes u32
--  48 reserved u32 = 0
--  52 pre-bias (if flag): exponent i16, cols mantissas i32
--     bias (if flag): exponent i16, rows mantissas i32
--     names: names-bytes bytes of text, one line per row
--     rows: per row exponent i16, cols mantissas i32
--  end CRC-32 u32 of all preceding bytes
--  The sections come before the rows so a reader can stream the rows.
--  Row r means W (r, c) = M * 2 ** (E_r - Frac_Bits).

with Ada.Streams;      use Ada.Streams;
with Interfaces;
with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.Matrix_Files
  with Pure
is

   Format_Version  : constant := 1;
   Header_Bytes    : constant := 52;
   Trailer_Bytes   : constant := 4;
   Max_Names_Bytes : constant := 2 ** 26;

   subtype Tag_String is String (1 .. 16);

   type Mx_Kind is (Translator, Probe, SAE);
   type Trainer_Kind is (Imported, Class_Mean, Hinge_SVM);

   type Mx_Info is record
      Kind        : Mx_Kind      := Probe;
      Tag         : Tag_String   := [others => Character'Val (0)];
      Rows        : Vocab_Count  := 0;
      Cols        : Dim_Count    := 0;
      Has_Bias    : Boolean      := False;
      Has_Pre     : Boolean      := False;
      Trainer     : Trainer_Kind := Imported;
      Seed        : Interfaces.Unsigned_64 := 0;
      Names_Bytes : Natural      := 0;
   end record;

   function Valid_Shape (H : Mx_Info) return Boolean is
     (H.Rows >= 1 and then H.Cols >= 1
      and then H.Names_Bytes <= Max_Names_Bytes
      and then (case H.Kind is
                  when Translator =>
                    H.Rows = H.Cols and then not H.Has_Pre
                    and then H.Names_Bytes = 0 and then H.Trainer = Imported,
                  when Probe =>
                    not H.Has_Pre and then H.Rows <= Max_Classes,
                  when SAE =>
                    H.Names_Bytes = 0 and then H.Trainer = Imported));

   subtype Size is Long_Long_Integer range 0 .. 2 ** 50;

   function Vec_Bytes (N : Natural) return Size is
     (2 + 4 * Size (N))
   with Pre => N <= Max_Vocab;

   --  The pre-bias, when present, starts at Header_Bytes.
   function Bias_Offset (H : Mx_Info) return Size is
     (Header_Bytes + (if H.Has_Pre then Vec_Bytes (H.Cols) else 0));

   function Names_Offset (H : Mx_Info) return Size is
     (Bias_Offset (H) + (if H.Has_Bias then Vec_Bytes (H.Rows) else 0));

   function Rows_Offset (H : Mx_Info) return Size is
     (Names_Offset (H) + Size (H.Names_Bytes))
   with Pre => H.Names_Bytes <= Max_Names_Bytes;

   function File_Size (H : Mx_Info) return Size is
     (Rows_Offset (H) + Size (H.Rows) * Vec_Bytes (H.Cols) + Trailer_Bytes)
   with Pre => H.Names_Bytes <= Max_Names_Bytes;

   procedure Encode_Header (H : Mx_Info; Buf : out Stream_Element_Array)
   with
     Pre => Valid_Shape (H) and then Buf'First >= 0
            and then Buf'Length = Header_Bytes;

   --  Magic, version, kind, flags, trainer, reserved field, sizes, and
   --  that the file is exactly File_Size (H) bytes long.
   procedure Read_Header
     (Buf : Stream_Element_Array; File_Bytes : Size;
      H : out Mx_Info; S : out Status)
   with
     Pre  => Buf'First >= 0 and then Buf'Length >= Header_Bytes,
     Post => (if S.Code = Ok then Valid_Shape (H)
                and then File_Size (H) = File_Bytes
              else S.Code in Bad_Magic | Bad_Version | Bad_Kind | Bad_Flags
                             | Bad_Size | Bad_Length);

   --  One vector (a row, the bias or the pre-bias): exponent, mantissas.
   procedure Encode_Vec
     (M : Mantissa_Array; E : Exponent; Buf : out Stream_Element_Array)
   with
     Pre => M'Length <= Max_Vocab and then Buf'First >= 0
            and then Buf'Length = Vec_Bytes (M'Length);

   --  Exponent range (Bad_Exponent, Index 0), then every mantissa range
   --  (Bad_Mantissa, Index = element).
   procedure Decode_Vec
     (Buf : Stream_Element_Array; M : out Mantissa_Array; E : out Exponent;
      S : out Status)
   with
     Pre  => M'Length <= Max_Vocab and then Buf'First >= 0
             and then Buf'Length = Vec_Bytes (M'Length),
     Post => (if S.Code /= Ok then
                (S.Code = Bad_Exponent and then S.Index = 0)
                or else (S.Code = Bad_Mantissa
                         and then S.Index < M'Length));

end Neuralese.Matrix_Files;
