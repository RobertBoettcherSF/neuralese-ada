--  Neuralese.Scaled: block floating point helpers.
--  A vector is a mantissa array M plus one exponent E; element I means
--  M (I) * 2 ** (E - Frac_Bits). A Wide value (a dot product or a
--  squared distance) means Mant * 2 ** (Exp - Frac_Bits).
--  Every right shift rounds half to even.

package Neuralese.Scaled
  with Pure
is

   type Mantissa_Array is array (Natural range <>) of Mantissa;
   type Exponent_Array is array (Natural range <>) of Exponent;

   type Wide is record
      Mant : Accum         := 0;
      Exp  : Wide_Exponent := 0;
   end record;

   subtype Shift_Operand is Long_Long_Integer range -Accum_Bound .. Accum_Bound;

   --  X / 2 ** K, rounded half to even.
   function Shift_Right_Even
     (X : Shift_Operand; K : Natural) return Long_Long_Integer
   with
     Post =>
       abs Shift_Right_Even'Result <= abs X
       and then (if K = 0 then Shift_Right_Even'Result = X)
       and then (if X >= 0 then Shift_Right_Even'Result >= 0
                 else Shift_Right_Even'Result <= 0);

   --  Largest |M (I)|; 0 for an empty array.
   function Max_Abs (M : Mantissa_Array) return Natural
   with
     Post =>
       Max_Abs'Result <= Mantissa_Bound
       and then (for all I in M'Range =>
                   Long_Long_Integer (abs M (I))
                     <= Long_Long_Integer (Max_Abs'Result));

   --  Exact comparison of two wide values: -1, 0 or 1.
   function Compare (A, B : Wide) return Integer
   with Post => Compare'Result in -1 .. 1;

   --  Exact left shift so the largest mantissa is as large as possible
   --  (at most Mantissa_Bound) without taking E below its lower bound.
   --  Values do not change.
   procedure Normalise (M : in out Mantissa_Array; E : in out Exponent)
   with
     Post =>
       E <= E'Old
       and then (for all I in M'Range =>
                   Long_Long_Integer (M (I))
                     = Long_Long_Integer (M'Old (I))
                       * 2 ** Natural (Integer (E'Old) - Integer (E)));

   --  N / D, rounded half to even (exact rational rounding).
   function Div_Round_Even
     (N : Shift_Operand; D : Positive) return Long_Long_Integer
   with
     Post =>
       abs Div_Round_Even'Result <= abs N
       and then (if D = 1 then Div_Round_Even'Result = N);

   --  Move M from exponent From to the larger or equal exponent To:
   --  every mantissa shifts right by To - From, half to even. Changed
   --  counts the elements whose value changed (low bits rounded away).
   procedure Rescale
     (M : in out Mantissa_Array; From, To : Exponent; Changed : out Natural)
   with
     Pre  => To >= From,
     Post => Changed <= M'Length
             and then (if To = From then Changed = 0);

end Neuralese.Scaled;
