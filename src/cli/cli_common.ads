--  Helpers shared by the item 5 commands (lens, translator, probe, sae,
--  vocab): errors, numbers as text, files, streamed float matrices and
--  the versioned text lists (vocab, labels, names, ids). CLI edge only.

with Ada.Streams;           use Ada.Streams;
with Ada.Streams.Stream_IO;
with Interfaces;            use Interfaces;
with Neuralese;             use Neuralese;
with Neuralese.Floats;      use Neuralese.Floats;
with Neuralese.Scaled;      use Neuralese.Scaled;

package Cli_Common is

   package SIO renames Ada.Streams.Stream_IO;

   Usage_Error : exception;   --  bad arguments or data: message, exit 1

   procedure Fail (Msg : String) with No_Return;

   function Img (N : Long_Long_Integer) return String;
   function Img (N : Integer) return String;
   function Img (X : Long_Float) return String;
   --  Short decimal (6 significant digits) for compact lines.
   function Short (X : Long_Float) return String;
   function Hex (V : Unsigned_32) return String;
   function Code_Name (C : Status_Code) return String;

   --  M * 2**(E - 16) as a decimal approximation (the core stays exact).
   function Approx (M : Long_Long_Integer; E : Integer) return Long_Float;

   function Parse_Kind (S : String) return Dtype;
   function Kind_Name (K : Dtype) return String;
   function Parse_Int (S : String; What : String) return Integer;

   function File_Bytes (Path : String) return Long_Long_Integer;
   function Exists (Path : String) return Boolean;

   procedure Read_File
     (Path : String; Buf : out Stream_Element_Array;
      Last : out Stream_Element_Offset);

   --  Opens Path for writing. An existing file is replaced only with
   --  Force or after "y" at the "Are you sure?" prompt.
   procedure Create_Out (F : in out SIO.File_Type; Path : String;
                         Force : Boolean);

   procedure Read_At
     (F : SIO.File_Type; Pos : Long_Long_Integer;
      Buf : out Stream_Element_Array);

   --  A float matrix in a .npy or raw .bin file, read row by row.
   type Matrix_Source is record
      Kind : Dtype := F32;
      Rows : Long_Long_Integer := 0;
      Cols : Long_Long_Integer := 0;
      Data : Long_Long_Integer := 0;   --  byte offset of row 0
   end record;

   --  Kind_Opt "" means: from the .npy header (raw needs it). Dim_Opt 0
   --  means: from the .npy header (raw needs it).
   procedure Open_Matrix
     (F : in out SIO.File_Type; Path : String; Kind_Opt : String;
      Dim_Opt : Natural; M : out Matrix_Source);

   --  Bits (0 .. Cols - 1) := row R, read from F through Buf.
   procedure Read_Row
     (F : SIO.File_Type; M : Matrix_Source; R : Long_Long_Integer;
      Buf : out Stream_Element_Array; Bits : out Bits_Array)
   with Pre => Bits'Length = M.Cols;

   --  Row R of a matrix that is already in memory at Buf (0 ..),
   --  optionally read as a column (Transpose).
   procedure Get_Row
     (Buf : Stream_Element_Array; M : Matrix_Source;
      R : Long_Long_Integer; Transpose : Boolean; Bits : out Bits_Array);

   --  A whole small float vector file (one row, or N x 1) imported with
   --  its own exponent. Errors name the file and the element.
   procedure Load_Vector
     (Path : String; Kind_Opt : String; V : out Mantissa_Array;
      N : out Natural; E : out Exponent);

   --  Text lists: first line "# nl<Kind> v1 rows=N", then N lines.
   --  Allowed escapes: \\ \n \t \r \xHH. Start (I) .. Start (I + 1) - 2
   --  is line I (without its newline).
   type Offset_Array is array (Natural range <>) of Natural;

   procedure Load_List
     (Path : String; Kind : String; Text : out Stream_Element_Array;
      Start : out Offset_Array; Rows : out Natural; Id : out Unsigned_32);

   function Line (Text : Stream_Element_Array; Start : Offset_Array;
                  I : Natural) return String;

   function Tag_Text (T : String) return String;
   function Tag_Of (S : String) return String;

end Cli_Common;
