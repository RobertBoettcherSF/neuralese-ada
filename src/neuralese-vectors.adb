package body Neuralese.Vectors is

   function Dot
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent) return Wide
   is
      Sum  : Long_Long_Integer := 0;
      Term : Long_Long_Integer;
   begin
      for K in 0 .. A'Length - 1 loop
         Term := Shift_Right_Even
           (Long_Long_Integer (A (A'First + K))
              * Long_Long_Integer (B (B'First + K)),
            Frac_Bits);
         pragma Assert (abs Term <= 2 ** 44);
         Sum := Sum + Term;
         pragma Loop_Invariant
           (abs Sum <= Long_Long_Integer (K + 1) * 2 ** 44);
      end loop;
      return (Mant => Accum (Sum),
              Exp  => Wide_Exponent (EA) + Wide_Exponent (EB));
   end Dot;

   function Sq_Distance
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent) return Wide
   is
      Top  : constant Exponent := Exponent'Max (EA, EB);
      SA   : constant Natural := Natural (Integer (Top) - Integer (EA));
      SB   : constant Natural := Natural (Integer (Top) - Integer (EB));
      Sum  : Long_Long_Integer := 0;
      Diff : Long_Long_Integer;
   begin
      for K in 0 .. A'Length - 1 loop
         --  At most one side is shifted (the other has the top exponent);
         --  a shift by 0 is skipped, it would return its operand.
         if SA = 0 and then SB = 0 then
            Diff := Long_Long_Integer (A (A'First + K))
                  - Long_Long_Integer (B (B'First + K));
         elsif SA = 0 then
            Diff := Long_Long_Integer (A (A'First + K))
                  - Shift_Right_Even (Long_Long_Integer (B (B'First + K)), SB);
         else
            Diff := Shift_Right_Even (Long_Long_Integer (A (A'First + K)), SA)
                  - Long_Long_Integer (B (B'First + K));
         end if;
         pragma Assert (abs Diff <= 2 ** 31);
         Sum := Sum + Shift_Right_Even (Diff * Diff, Frac_Bits);
         pragma Loop_Invariant
           (Sum >= 0 and then Sum <= Long_Long_Integer (K + 1) * 2 ** 46);
      end loop;
      return (Mant => Accum (Sum), Exp => 2 * Wide_Exponent (Top));
   end Sq_Distance;

   procedure Add
     (A : Mantissa_Array; EA : Exponent;
      B : Mantissa_Array; EB : Exponent;
      R : out Mantissa_Array; ER : out Exponent; S : out Status)
   is
      Top  : constant Exponent := Exponent'Max (EA, EB);
      SA   : constant Natural := Natural (Integer (Top) - Integer (EA));
      SB   : constant Natural := Natural (Integer (Top) - Integer (EB));
      Big  : Boolean := False;
      Pos  : Natural := 0;
      V    : Long_Long_Integer;
   begin
      --  First pass: does any sum leave the mantissa range?
      for K in 0 .. A'Length - 1 loop
         V := Shift_Right_Even (Long_Long_Integer (A (A'First + K)), SA)
            + Shift_Right_Even (Long_Long_Integer (B (B'First + K)), SB);
         if abs V > Mantissa_Bound and then not Big then
            Big := True;
            Pos := K;
         end if;
      end loop;

      if Big and then Top = Exponent'Last then
         R := [others => 0];
         ER := Top;
         S := (Code => Exponent_Overflow, Index => Pos);
         return;
      end if;

      for K in 0 .. A'Length - 1 loop
         V := Shift_Right_Even (Long_Long_Integer (A (A'First + K)), SA)
            + Shift_Right_Even (Long_Long_Integer (B (B'First + K)), SB);
         if Big then
            V := Shift_Right_Even (V, 1);
         end if;
         pragma Assert (abs V <= Mantissa_Bound);
         R (R'First + K) := Mantissa (V);
      end loop;
      ER := (if Big then Top + 1 else Top);
      S := (Code => Ok, Index => 0);
   end Add;

   procedure Scale
     (A : Mantissa_Array; EA : Exponent; F : Mantissa;
      R : out Mantissa_Array; ER : out Exponent; S : out Status)
   is
      Top : Long_Long_Integer := 0;
      Pos : Natural := 0;
      P   : Long_Long_Integer;
      K   : Natural := 0;
   begin
      for I in 0 .. A'Length - 1 loop
         P := abs (Long_Long_Integer (A (A'First + I)) * Long_Long_Integer (F));
         if P > Top then
            Top := P;
            Pos := I;
         end if;
      end loop;
      --  Half-to-even rounding is monotone and symmetric, so the largest
      --  rounded magnitude comes from the largest product.
      while Shift_Right_Even (Top, Frac_Bits + K) > Mantissa_Bound loop
         K := K + 1;
         pragma Loop_Invariant (K <= 30);
      end loop;
      if Integer (EA) + K > Integer (Exponent'Last) then
         R := [others => 0];
         ER := EA;
         S := (Code => Exponent_Overflow, Index => Pos);
         return;
      end if;
      for I in 0 .. A'Length - 1 loop
         R (R'First + I) := Mantissa (Shift_Right_Even
           (Long_Long_Integer (A (A'First + I)) * Long_Long_Integer (F),
            Frac_Bits + K));
      end loop;
      ER := Exponent (Integer (EA) + K);
      S := (Code => Ok, Index => 0);
   end Scale;

end Neuralese.Vectors;
