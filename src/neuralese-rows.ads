--  Neuralese.Rows: scoring many rows against one vector (item 5).
--  Shared by the lens, the probes and the sparse-autoencoder encoder.
--
--  A row score is a Wide value (Vectors.Dot, optionally plus a bias).
--  Top-k keeps the K best rows offered in increasing row order. A row
--  enters only when it is strictly better than the current last entry,
--  so among equal scores the lowest row index always wins.
--  Pack turns an array of Wide values into one block floating point
--  vector with one exponent, rounding half to even once.

with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.Rows
  with Pure
is

   Max_Top : constant := 100;

   type Hit is record
      Row   : Natural := 0;
      Score : Wide    := (Mant => 0, Exp => 0);
   end record;

   type Hit_Array is array (Natural range <>) of Hit;
   type Wide_Array is array (Natural range <>) of Wide;

   --  A is better than B: higher score, or equal score and lower row.
   function Better (A, B : Hit) return Boolean is
     (Compare (A.Score, B.Score) > 0
      or else (Compare (A.Score, B.Score) = 0 and then A.Row < B.Row));

   --  The first Fill entries are in best-first order.
   function Sorted (T : Hit_Array; Fill : Natural) return Boolean is
     (Fill <= T'Length
      and then (for all I in T'First .. T'First + Fill - 2 =>
                  Better (T (I), T (I + 1))));

   --  Every kept row is below Row (rows are offered in increasing order).
   function All_Below (T : Hit_Array; Fill : Natural; Row : Natural)
     return Boolean
   is (Fill <= T'Length
       and then (for all I in T'First .. T'First + Fill - 1 =>
                   T (I).Row < Row));

   --  Offer row Row with score Sc to the top list T (Fill entries used).
   procedure Offer
     (T : in out Hit_Array; Fill : in out Natural; Row : Natural; Sc : Wide)
   with
     Pre  => T'Length in 1 .. Max_Top
             and then T'Last < Natural'Last - Max_Top
             and then Fill <= T'Length
             and then Sorted (T, Fill)
             and then All_Below (T, Fill, Row),
     Post => Sorted (T, Fill)
             and then Fill = Natural'Min (Fill'Old + 1, T'Length)
             and then All_Below (T, Fill, Row + 1);

   --  A + B, aligned to the larger exponent (the other operand shifts
   --  right, half to even). Exact when the exponents are equal.
   function Add_Wide (A, B : Wide) return Wide
   with
     Pre  => abs Long_Long_Integer (A.Mant) <= 2 ** 61
             and then abs Long_Long_Integer (B.Mant) <= 2 ** 61,
     Post => Add_Wide'Result.Exp = Wide_Exponent'Max (A.Exp, B.Exp);

   --  A vector element as a Wide value (same number, exact).
   function As_Wide (M : Mantissa; E : Exponent) return Wide is
     ((Mant => Accum (M), Exp => Wide_Exponent (E)));

   --  M (I) * 2 ** (E - Frac_Bits) = W (I), rounded half to even, with
   --  the smallest E in the exponent range that keeps every mantissa
   --  within +-Mantissa_Bound. Too large for the top exponent is
   --  Exponent_Overflow (S.Index = element); M is then all zero.
   procedure Pack
     (W : Wide_Array; M : out Mantissa_Array; E : out Exponent;
      S : out Status)
   with
     Pre  => M'Length = W'Length and then W'Length <= Max_Dim,
     Post => (if S.Code /= Ok then
                S.Code = Exponent_Overflow and then S.Index < W'Length);

   --  R = X * G element by element (the final-norm gain), through W:
   --  each product is shifted right by Frac_Bits (half to even), then
   --  Pack rounds once more to one exponent.
   procedure Mul_Pack
     (X : Mantissa_Array; Ex : Exponent;
      G : Mantissa_Array; Eg : Exponent;
      W : out Wide_Array;
      R : out Mantissa_Array; Er : out Exponent; S : out Status)
   with
     Pre  => X'Length = G'Length and then W'Length = X'Length
             and then R'Length = X'Length and then X'Length <= Max_Dim,
     Post => (if S.Code /= Ok then S.Code = Exponent_Overflow);

end Neuralese.Rows;
