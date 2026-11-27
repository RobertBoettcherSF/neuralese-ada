--  Neuralese.FSQ: finite scalar quantization (arXiv 2309.15505).
--  Dimension d has Levels (d) evenly spaced levels on [-R, +R]:
--    level j means R * (2j - (L - 1)) / (L - 1),  j in 0 .. L - 1.
--  Quantize picks the nearest level exactly (no division): the boundary
--  between j and j + 1 is R * (2j + 1 - (L - 1)) / (L - 1), and
--  v * (L - 1) is compared with R * (2j + 1 - (L - 1)) as Wide values.
--  A value exactly on a boundary goes to the even level (half to even).
--  A value outside [-R, +R] snaps to the end level and is counted in
--  Snapped; with Strict it is the error Saturated instead.
--  R is Rm * 2 ** (Er - Frac_Bits), Rm > 0.

with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.FSQ
  with Pure
is

   Max_Levels : constant := 256;

   subtype Level_Count is Positive range 2 .. Max_Levels;
   type Level_Index is range 0 .. Max_Levels - 1 with Size => 8;

   type Level_Count_Array is array (Natural range <>) of Level_Count;
   type Level_Array is array (Natural range <>) of Level_Index;

   function Below (Idx : Level_Array; Levels : Level_Count_Array)
     return Boolean
   is (for all I in Idx'Range =>
         Natural (Idx (I)) < Levels (I - Idx'First + Levels'First))
   with Pre => Idx'Length = Levels'Length;

   procedure Quantize
     (V         : Mantissa_Array;
      Ev        : Exponent;
      Levels    : Level_Count_Array;
      Rm        : Mantissa;
      Er        : Exponent;
      Strict    : Boolean;
      Idx       : out Level_Array;
      Snapped   : out Natural;
      S         : out Status)
   with
     Pre  => V'Length = Levels'Length and then Idx'Length = V'Length
             and then V'Length <= Max_Dim and then Rm > 0,
     Post =>
       Snapped <= V'Length
       and then (if S.Code = Ok then Below (Idx, Levels)
                 and then (if Strict then Snapped = 0)
                 else Strict and then S.Code = Saturated
                      and then S.Index < V'Length);

   --  The exponent the decoded vector gets: R normalised (mantissa at
   --  least 2**29 when the exponent range allows).
   procedure Normalised_Range
     (Rm : Mantissa; Er : Exponent; Rn : out Mantissa; En : out Exponent)
   with
     Pre  => Rm > 0,
     Post => Rn >= Rm and then En <= Er;

   --  M (d) = level Idx (d) value rounded half to even at exponent E.
   procedure Dequantize
     (Idx    : Level_Array;
      Levels : Level_Count_Array;
      Rm     : Mantissa;
      Er     : Exponent;
      M      : out Mantissa_Array;
      E      : out Exponent)
   with
     Pre  => Idx'Length = Levels'Length and then M'Length = Idx'Length
             and then Idx'Length <= Max_Dim and then Rm > 0
             and then Below (Idx, Levels);

   --  Mixed-radix packing of one step (dimension 0 is the lowest digit),
   --  as in the paper: Sum Idx (d) * Prod_{e<d} Levels (e).
   function Product (Levels : Level_Count_Array) return Long_Long_Integer
   with Post => Product'Result >= 1;

   function Pack (Idx : Level_Array; Levels : Level_Count_Array)
     return Long_Long_Integer
   with
     Pre  => Idx'Length = Levels'Length and then Below (Idx, Levels)
             and then Product (Levels) <= 2 ** 62,
     Post => Pack'Result in 0 .. Product (Levels) - 1;

end Neuralese.FSQ;
