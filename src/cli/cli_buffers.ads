--  Static buffers for the CLI, sized by the CAPACITY build preset.
--  Library-level, so nothing large lives on the stack or the heap.

with Ada.Streams;       use Ada.Streams;
with Cli_Capacity;
with Neuralese;
with Neuralese.Scaled;  use Neuralese.Scaled;
with Neuralese.Floats;  use Neuralese.Floats;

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

end Cli_Buffers;
