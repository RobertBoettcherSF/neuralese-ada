--  Neuralese.Vectors: arithmetic on block floating point vectors
--  (mantissas plus one exponent each) with different exponents.
--  Overflow bounds (docs/DESIGN.md, section 4):
--    dot term   |Ma * Mb| <= 2**60, shifted by Frac_Bits -> <= 2**44,
--               Max_Dim terms -> <= 2**60;
--    distance   aligned difference <= 2**31, squared <= 2**62,
--               shifted -> <= 2**46, Max_Dim terms -> <= 2**62.
--  Alignment shifts the smaller-exponent vector right, half to even.

with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.Vectors
  with Pure
is

   function Dot
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent) return Wide
   with
     Pre  => A'Length = B'Length and then A'Length <= Max_Dim,
     Post => Dot'Result.Exp = Wide_Exponent (EA) + Wide_Exponent (EB);

   function Sq_Distance
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent) return Wide
   with
     Pre  => A'Length = B'Length and then A'Length <= Max_Dim,
     Post =>
       Sq_Distance'Result.Mant >= 0
       and then Sq_Distance'Result.Exp
                  = 2 * Wide_Exponent (Exponent'Max (EA, EB));

   --  R = A + B. When a sum leaves +-Mantissa_Bound, every mantissa is
   --  shifted right by one (half to even) and the exponent goes up by one.
   --  At the top exponent that is Exponent_Overflow, never a clamp.
   procedure Add
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent;
      R : out Mantissa_Array; ER : out Exponent; S : out Status)
   with
     Pre  => A'Length = B'Length and then R'Length = A'Length
             and then A'Length <= Max_Dim,
     Post =>
       (if S.Code = Ok then
          Integer (ER) - Integer (Exponent'Max (EA, EB)) in 0 .. 1
        else S.Code = Exponent_Overflow);

   --  R = A * F, where F means F * 2 ** (-Frac_Bits). The exponent rises
   --  by as many steps as needed to keep mantissas in range.
   procedure Scale
     (A : Mantissa_Array; EA : Exponent; F : Mantissa;
      R : out Mantissa_Array; ER : out Exponent; S : out Status)
   with
     Pre  => R'Length = A'Length and then A'Length <= Max_Dim,
     Post =>
       (if S.Code = Ok then ER >= EA
        else S.Code = Exponent_Overflow);

end Neuralese.Vectors;
