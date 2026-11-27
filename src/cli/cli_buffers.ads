--  Static buffers for the CLI, sized by the CAPACITY build preset.
--  Library-level, so nothing large lives on the stack or the heap.

with Ada.Streams;       use Ada.Streams;
with Cli_Capacity;
with Neuralese;
with Neuralese.Scaled;  use Neuralese.Scaled;
with Neuralese.Floats;  use Neuralese.Floats;
with Neuralese.Codebook; use Neuralese.Codebook;
with Neuralese.FSQ;      use Neuralese.FSQ;
with Neuralese.KMeans;   use Neuralese.KMeans;

package Cli_Buffers is

   Capacity : constant := Cli_Capacity.Mantissas;

   --  Input file: raw data up to 8 bytes per value plus a header.
   In_Bytes  : constant := 8 * Capacity + 65_536;
   --  A message for Capacity mantissas.
   Msg_Bytes : constant := 4 * Capacity + 2 * Neuralese.Max_Steps + 1_024;

   Buf_A   : Stream_Element_Array (0 .. In_Bytes - 1);
   Buf_B   : Stream_Element_Array (0 .. Msg_Bytes - 1);
   Store_A : Mantissa_Array (0 .. Capacity - 1);
   Store_B : Mantissa_Array (0 .. Capacity - 1);
   Exps_A  : Exponent_Array (0 .. Neuralese.Max_Steps - 1);
   Exps_B  : Exponent_Array (0 .. Neuralese.Max_Steps - 1);
   Row     : Bits_Array (0 .. Neuralese.Max_Dim - 1);
   Row_Out : Stream_Element_Array (0 .. 8 * Neuralese.Max_Dim - 1);


   --  Item 3: symbols, FSQ levels, k-means work arrays.
   Train_Rows : constant := 65_536;
   Symbols : Symbol_Array (0 .. Neuralese.Max_Steps - 1);
   Counts  : Count_Array (0 .. Neuralese.Max_Codes - 1);
   Assign  : Symbol_Array (0 .. Train_Rows - 1);
   Perm    : Count_Array (0 .. Train_Rows - 1);
   Sums    : Sum_Array (0 .. Neuralese.Max_Dim - 1);
   Levels  : Level_Count_Array (0 .. Neuralese.Max_Dim - 1);
   Idx     : Level_Array (0 .. Capacity - 1);

end Cli_Buffers;
