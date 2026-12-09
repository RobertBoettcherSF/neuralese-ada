--  Static buffers for the item 5 commands (no heap). Large arrays are
--  library-level; untouched pages cost no memory.

with Ada.Streams;        use Ada.Streams;
with Cli_Capacity;
with Cli_Common;         use Cli_Common;
with Neuralese;
with Neuralese.Codebook; use Neuralese.Codebook;
with Neuralese.Floats;   use Neuralese.Floats;
with Neuralese.KMeans;   use Neuralese.KMeans;
with Neuralese.Probes;   use Neuralese.Probes;
with Neuralese.Rows;     use Neuralese.Rows;
with Neuralese.Scaled;   use Neuralese.Scaled;

package Item5_Buffers is

   Capacity    : constant := Cli_Capacity.Mantissas;
   Block_Bytes : constant := 16 * 2 ** 20;   --  one streamed block

   Block     : Stream_Element_Array (0 .. Block_Bytes - 1);
   Row_Bits  : Bits_Array (0 .. Neuralese.Max_Dim - 1);
   Row_M     : Mantissa_Array (0 .. Neuralese.Max_Dim);
   Gain      : Mantissa_Array (0 .. Neuralese.Max_Dim - 1);
   Pre_Bias  : Mantissa_Array (0 .. Neuralese.Max_Dim - 1);
   Bias      : Mantissa_Array (0 .. Neuralese.Max_Vocab - 1);
   Row_Exps  : Exponent_Array (0 .. Neuralese.Max_Vocab - 1);
   Wide_W    : Wide_Array (0 .. Neuralese.Max_Vocab - 1);

   --  Top-k lists, one per message step.
   Hits  : Hit_Array (0 .. Neuralese.Max_Steps * Max_Top - 1);
   Fills : array (0 .. Neuralese.Max_Steps - 1) of Natural;
   Active : array (0 .. Neuralese.Max_Steps - 1) of Natural;
   Target_Row   : array (0 .. Neuralese.Max_Steps - 1) of Integer;
   Target_Score : Wide_Array (0 .. Neuralese.Max_Steps - 1);
   Above        : array (0 .. Neuralese.Max_Steps - 1) of Natural;
   Selected     : array (0 .. Neuralese.Max_Steps - 1) of Natural;

   --  Text lists.
   Vocab_Text  : Stream_Element_Array (0 .. 32 * 2 ** 20 - 1);
   Vocab_Start : Offset_Array (0 .. Neuralese.Max_Vocab);
   Label_Text  : Stream_Element_Array (0 .. 16 * 2 ** 20 - 1);
   Label_Start : Offset_Array (0 .. Max_Samples);
   Names_Text  : Stream_Element_Array (0 .. 4 * 2 ** 20 - 1);
   Names_Start : Offset_Array (0 .. Neuralese.Max_Classes);

   --  Probes.
   Labels     : Class_Array (0 .. Max_Samples - 1);
   Ctl_Labels : Class_Array (0 .. Max_Samples - 1);
   Train_Rows : Index_Array (0 .. Max_Samples - 1);
   Test_Rows  : Index_Array (0 .. Max_Samples - 1);
   Order      : Index_Array (0 .. Max_Samples - 1);
   Perm       : Index_Array (0 .. Max_Samples - 1);
   Class_Exps : Exponent_Array (0 .. Neuralese.Max_Classes - 1);
   Class_Bias : Mantissa_Array (0 .. Neuralese.Max_Classes - 1);
   Class_N    : Count_Array (0 .. Neuralese.Max_Classes - 1);
   Confusion  : Count_Array
     (0 .. Neuralese.Max_Classes * Neuralese.Max_Classes - 1);
   --  Class sums and SVM work rows: at most Max_Classes x Max_Dim values
   --  (and never more than the build's capacity).
   Class_Values : constant :=
     Integer'Min (Capacity, Neuralese.Max_Classes * Neuralese.Max_Dim);
   Sums_C     : Sum_Array (0 .. Class_Values - 1);
   Work_W     : Mantissa_Array (0 .. Class_Values + Neuralese.Max_Classes - 1);
   Xa, Neg, Tmp : Mantissa_Array (0 .. Neuralese.Max_Dim);

end Item5_Buffers;
