package body Neuralese.Scaled is

   function Shift_Right_Even
     (X : Shift_Operand; K : Natural) return Long_Long_Integer
   is
      D, R, Q, Half : Long_Long_Integer;
   begin
      if K = 0 then
         return X;
      elsif K >= 63 then
         --  |X| / 2**K <= 2**62 / 2**63 = 1/2; a tie rounds to even 0.
         return 0;
      end if;
      D := 2 ** K;
      R := X mod D;          --  0 <= R < D
      Q := (X - R) / D;      --  floor (X / D), exact
      Half := D / 2;
      if R > Half or else (R = Half and then Q mod 2 /= 0) then
         Q := Q + 1;
      end if;
      return Q;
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

end Neuralese.Scaled;
