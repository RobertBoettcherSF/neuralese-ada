package body Neuralese.Rows is

   procedure Offer
     (T : in out Hit_Array; Fill : in out Natural; Row : Natural; Sc : Wide)
   is
      New_Hit : constant Hit := (Row => Row, Score => Sc);
      B       : constant Natural := T'First;
      P       : Natural;
      Last    : Natural;
   begin
      --  A full list keeps its last entry unless the new row is strictly
      --  better; ties stay with the lower (earlier) row.
      if Fill = T'Length and then not Better (New_Hit, T (B + Fill - 1)) then
         return;
      end if;
      --  First position whose entry the new row beats.
      P := 0;
      while P < Fill and then not Better (New_Hit, T (B + P)) loop
         P := P + 1;
         pragma Loop_Invariant (P <= Fill);
      end loop;
      Last := Natural'Min (Fill, T'Length - 1);
      for I in reverse P + 1 .. Last loop
         T (B + I) := T (B + I - 1);
      end loop;
      T (B + P) := New_Hit;
      Fill := Natural'Min (Fill + 1, T'Length);
   end Offer;

   function Add_Wide (A, B : Wide) return Wide is
      D : Natural;
   begin
      if A.Exp >= B.Exp then
         D := Natural (A.Exp - B.Exp);
         return (Mant => Accum (Long_Long_Integer (A.Mant)
                                + Shift_Right_Even (Long_Long_Integer (B.Mant), D)),
                 Exp  => A.Exp);
      else
         D := Natural (B.Exp - A.Exp);
         return (Mant => Accum (Shift_Right_Even (Long_Long_Integer (A.Mant), D)
                                + Long_Long_Integer (B.Mant)),
                 Exp  => B.Exp);
      end if;
   end Add_Wide;

   --  Smallest K with |round (A / 2**K)| <= Mantissa_Bound for A > 0
   --  (K < 0 is an exact left shift).
   function Need_Shift (A : Long_Long_Integer) return Integer
   with Pre => A in 1 .. 2 ** 62
   is
      Bits : Natural := 0;
      V    : Long_Long_Integer := A;
      K    : Integer;

      function Fits (K : Integer) return Boolean is
        (if K <= 0 then A <= 2 ** (30 + K)
         else Shift_Right_Even (A, K) <= Mantissa_Bound)
      with Pre => K in -30 .. 62;
   begin
      while V > 0 loop
         V := V / 2;
         Bits := Bits + 1;
         pragma Loop_Invariant (Bits <= 63);
      end loop;
      --  A < 2**Bits, so A / 2**(Bits - 30) < 2**30: K = Bits - 30 fits.
      K := Integer'Max (Bits - 32, -30);
      while not Fits (K) loop
         K := K + 1;
         pragma Loop_Invariant (K <= Bits - 30);
      end loop;
      return K;
   end Need_Shift;

   procedure Pack
     (W : Wide_Array; M : out Mantissa_Array; E : out Exponent;
      S : out Status)
   is
      Need : Integer := Integer (Exponent'First);
      Pos  : Natural := 0;
      N    : Integer;
      K    : Integer;
      A    : Long_Long_Integer;
   begin
      M := [others => 0];
      E := Exponent'First;
      S := (Code => Ok, Index => 0);
      for I in 0 .. W'Length - 1 loop
         A := abs Long_Long_Integer (W (W'First + I).Mant);
         if A > 0 then
            N := Integer (W (W'First + I).Exp) + Need_Shift (A);
            if N > Need then
               Need := N;
               Pos := I;
            end if;
         end if;
      end loop;
      if Need > Integer (Exponent'Last) then
         E := Exponent'Last;
         S := (Code => Exponent_Overflow, Index => Pos);
         return;
      end if;
      E := Exponent (Need);
      for I in 0 .. W'Length - 1 loop
         A := Long_Long_Integer (W (W'First + I).Mant);
         if A /= 0 then
            --  M = A * 2 ** (Exp - E); this element needs at most Need.
            K := Integer (E) - Integer (W (W'First + I).Exp);
            if K <= 0 then
               M (M'First + I) := Mantissa (A * 2 ** (-K));
            else
               M (M'First + I) := Mantissa (Shift_Right_Even (A, K));
            end if;
         end if;
      end loop;
   end Pack;

   procedure Mul_Pack
     (X : Mantissa_Array; Ex : Exponent;
      G : Mantissa_Array; Eg : Exponent;
      W : out Wide_Array;
      R : out Mantissa_Array; Er : out Exponent; S : out Status)
   is
   begin
      for I in 0 .. X'Length - 1 loop
         W (W'First + I) :=
           (Mant => Accum (Shift_Right_Even
                             (Long_Long_Integer (X (X'First + I))
                              * Long_Long_Integer (G (G'First + I)),
                              Frac_Bits)),
            Exp  => Wide_Exponent (Ex) + Wide_Exponent (Eg));
      end loop;
      Pack (W, R, Er, S);
   end Mul_Pack;

end Neuralese.Rows;
