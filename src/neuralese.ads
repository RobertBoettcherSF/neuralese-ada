--  Neuralese: shared sizes and number types for the toolkit.
--  No logic here. The bounds follow docs/DESIGN.md, section 4.
--  Values are block floating point: element I of a vector means
--  M (I) * 2 ** (E - Frac_Bits), with one exponent E per vector.

package Neuralese
  with Pure
is

   Version : constant String := "0.1";

   --  Size bounds (run-time sizes must stay within these).
   Max_Dim   : constant := 65_536;
   Max_Codes : constant := 65_536;
   Max_Steps : constant := 4_096;
   Max_Vocab : constant := 262_144;

   --  Number format.
   Frac_Bits      : constant := 16;
   Mantissa_Bound : constant := 2 ** 30;
   Exponent_Bound : constant := 160;
   Accum_Bound    : constant := 2 ** 62;

   subtype Dim_Count is Natural range 0 .. Max_Dim;
   subtype Dim_Index is Positive range 1 .. Max_Dim;

   subtype Code_Count is Natural range 0 .. Max_Codes;
   type Symbol is range 0 .. Max_Codes - 1 with Size => 16;

   subtype Step_Count is Natural range 0 .. Max_Steps;
   subtype Step_Index is Positive range 1 .. Max_Steps;

   subtype Vocab_Count is Natural range 0 .. Max_Vocab;
   subtype Vocab_Index is Positive range 1 .. Max_Vocab;

   --  One element of a vector, before the vector's exponent is applied.
   type Mantissa is range -Mantissa_Bound .. Mantissa_Bound
     with Size => 32;

   --  One exponent per vector.
   type Exponent is range -Exponent_Bound .. Exponent_Bound;

   --  Sums of products and squared differences.
   type Accum is range -Accum_Bound .. Accum_Bound;

   --  Exponent of a product or a squared distance (Ea + Eb).
   type Wide_Exponent is range -2 * Exponent_Bound .. 2 * Exponent_Bound;

   --  Design bounds, checked when this unit compiles.
   --  Dot: |Ma * Mb| <= 2**60, shifted right by Frac_Bits, Max_Dim terms.
   pragma Compile_Time_Error
     (Max_Dim * (Mantissa_Bound ** 2 / 2 ** Frac_Bits) > Accum_Bound,
      "dot product can overflow Accum");

   --  Distance: aligned difference <= 2**31, squared, shifted, Max_Dim terms.
   pragma Compile_Time_Error
     (Max_Dim * ((2 * Mantissa_Bound) ** 2 / 2 ** Frac_Bits) > Accum_Bound,
      "squared distance can overflow Accum");

   --  A squared difference must itself fit before the shift.
   pragma Compile_Time_Error
     ((2 * Mantissa_Bound) ** 2 > Accum_Bound,
      "squared difference can overflow Accum");

end Neuralese;
