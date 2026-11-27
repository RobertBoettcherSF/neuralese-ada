--  Minimal .npy (NumPy format 1.0 / 2.0 / 3.0) header reading and
--  writing for the CLI edge. Little-endian, C order only.

with Ada.Streams; use Ada.Streams;

package Npy is

   type Npy_Info is record
      Ok          : Boolean := False;
      Descr       : String (1 .. 3) := "   ";  --  e.g. "<f4", "|V2"
      Data_Offset : Stream_Element_Offset := 0;
      Steps       : Long_Long_Integer := 0;     --  product of leading axes
      Dim         : Long_Long_Integer := 0;     --  last axis
   end record;

   function Is_Npy (Buf : Stream_Element_Array) return Boolean;

   --  Fills Info; on failure Info.Ok is False and Error says why.
   procedure Parse
     (Buf   : Stream_Element_Array;
      Info  : out Npy_Info;
      Error : out String;
      Error_Last : out Natural);

   --  A version 1.0 header for a 2-D array (Steps, Dim), padded to 64.
   function Header (Descr : String; Steps, Dim : Natural)
     return Stream_Element_Array;

end Npy;
