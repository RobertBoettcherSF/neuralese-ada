with Interfaces;

package body Neuralese.Scaled is

   use Interfaces;

   --  Two's complement view back to a signed value.
   function To_Signed (U : Unsigned_64) return Long_Long_Integer is
     (if U >= 2 ** 63 then -Long_Long_Integer (not U) - 1
      else Long_Long_Integer (U));

   function Shift_Right_Even
     (X : Shift_Operand; K : Natural) return Long_Long_Integer
   is
      U    : Unsigned_64;
      Q    : Unsigned_64;
      R    : Unsigned_64;
      Half : Unsigned_64;
   begin
      if K = 0 then
         return X;
      elsif K >= 63 then
         --  |X| / 2**K <= 2**62 / 2**63 = 1/2; a tie rounds to even 0.
         return 0;
      end if;
      --  Shifts instead of division (same result): Q = floor (X / 2**K),
      --  R = X mod 2**K, then round half to even.
      U := Unsigned_64'Mod (X);
      Q := Shift_Right_Arithmetic (U, K);
      R := U and (Shift_Left (1, K) - 1);
      Half := Shift_Left (1, K - 1);
      if R > Half or else (R = Half and then (Q and 1) /= 0) then
         return To_Signed (Q) + 1;
      end if;
      return To_Signed (Q);
   end Shift_Right_Even;

   function Max_Abs (M : Mantissa_Array) return Natural is
      Best : Natural := 0;
   begin
      for I in M'Range loop
         if Natural (abs M (I)) > Best then
            Best := Natural (abs M (I));
         end if;
         --  Cheap at run time; the Post states the full property.
         pragma Loop_Invariant (Best <= Mantissa_Bound);
      end loop;
      return Best;
   end Max_Abs;

   --  floor (X / 2**D) and whether the division is exact, for D >= 0.
   procedure Floor_Shift
     (X : Accum; D : Natural; Q : out Long_Long_Integer; Exact : out Boolean)
   is
      P : Long_Long_Integer;
   begin
      if D = 0 then
         Q := Long_Long_Integer (X);
         Exact := True;
      elsif D >= 63 then
         --  |X| <= 2**62 < 2**D.
         Q := (if X >= 0 then 0 else -1);
         Exact := X = 0;
      else
         P := 2 ** D;
         Exact := Long_Long_Integer (X) mod P = 0;
         Q := (Long_Long_Integer (X) - Long_Long_Integer (X) mod P) / P;
      end if;
   end Floor_Shift;

   function Compare (A, B : Wide) return Integer is
      Q     : Long_Long_Integer;
      Exact : Boolean;
   begin
      if A.Exp >= B.Exp then
         --  A.Mant * 2**D  versus  B.Mant
         Floor_Shift (B.Mant, Natural (A.Exp - B.Exp), Q, Exact);
         if Long_Long_Integer (A.Mant) > Q then
            return 1;
         elsif Long_Long_Integer (A.Mant) = Q and then Exact then
            return 0;
         else
            return -1;
         end if;
      else
         return -Compare (A => B, B => A);
      end if;
   end Compare;

   procedure Normalise (M : in out Mantissa_Array; E : in out Exponent) is
      Top : constant Natural := Max_Abs (M);
      K   : Natural := 0;
   begin
      if Top = 0 then
         return;
      end if;
      while Long_Long_Integer (Top) * 2 ** (K + 1) <= Mantissa_Bound
        and then Integer (E) - (K + 1) >= Integer (Exponent'First)
      loop
         K := K + 1;
         pragma Loop_Invariant (K <= 30);
      end loop;
      if K > 0 then
         for I in M'Range loop
            M (I) := Mantissa (Long_Long_Integer (M (I)) * 2 ** K);
         end loop;
         E := Exponent (Integer (E) - K);
      end if;
   end Normalise;

   function Div_Round_Even
     (N : Shift_Operand; D : Positive) return Long_Long_Integer
   is
      DD : constant Long_Long_Integer := Long_Long_Integer (D);
      R  : constant Long_Long_Integer := N mod DD;   --  0 <= R < D
      Q  : Long_Long_Integer := (N - R) / DD;        --  floor (N / D)
   begin
      if 2 * R > DD or else (2 * R = DD and then Q mod 2 /= 0) then
         Q := Q + 1;
      end if;
      return Q;
   end Div_Round_Even;

   procedure Rescale
     (M : in out Mantissa_Array; From, To : Exponent; Changed : out Natural)
   is
      K : constant Natural := Natural (Integer (To) - Integer (From));
      V : Long_Long_Integer;
   begin
      Changed := 0;
      if K = 0 then
         return;
      end if;
      for I in M'Range loop
         V := Long_Long_Integer (M (I));
         if V /= 0 and then (K >= 31 or else V mod 2 ** K /= 0) then
            Changed := Changed + 1;
         end if;
         M (I) := Mantissa (Shift_Right_Even (V, K));
         pragma Loop_Invariant (Changed <= I - M'First + 1);
      end loop;
   end Rescale;

end Neuralese.Scaled;
