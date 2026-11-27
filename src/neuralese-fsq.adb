package body Neuralese.FSQ is

   --  Nearest level for one value, inside [-R, +R].
   function Level_Of
     (Vm : Mantissa; Ev : Exponent; L : Level_Count;
      Rm : Mantissa; Er : Exponent) return Level_Index
   is
      Lm1 : constant Long_Long_Integer := Long_Long_Integer (L - 1);
      Lhs : constant Wide :=
        (Mant => Accum (Long_Long_Integer (Vm) * Lm1),
         Exp  => Wide_Exponent (Ev));
      Lo  : Natural := 0;
      Hi  : Natural := L - 1;
      Mid : Natural;
      C   : Integer;
      Rhs : Wide;
   begin
      --  Answer in Lo .. Hi; boundary Mid sits between Mid and Mid + 1.
      while Lo < Hi loop
         Mid := (Lo + Hi) / 2;
         Rhs := (Mant => Accum (Long_Long_Integer (Rm)
                          * (2 * Long_Long_Integer (Mid) + 1 - Lm1)),
                 Exp  => Wide_Exponent (Er));
         C := Compare (Lhs, Rhs);
         if C < 0 then
            Hi := Mid;
         elsif C > 0 then
            Lo := Mid + 1;
         else
            return Level_Index (if Mid mod 2 = 0 then Mid else Mid + 1);
         end if;
         pragma Loop_Invariant (Lo <= Hi and then Hi <= L - 1);
      end loop;
      return Level_Index (Lo);
   end Level_Of;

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
   is
      R  : constant Wide := (Accum (Rm), Wide_Exponent (Er));
      Vw : Wide;
      L  : Level_Count;
   begin
      Idx := [others => 0];
      Snapped := 0;
      S := (Ok, 0);
      for I in 0 .. V'Length - 1 loop
         L := Levels (Levels'First + I);
         Vw := (Accum (V (V'First + I)), Wide_Exponent (Ev));
         if Compare (Vw, R) > 0 or else Compare (Vw, (-R.Mant, R.Exp)) < 0
         then
            Snapped := Snapped + 1;
            if Strict then
               S := (Saturated, I);
               return;
            end if;
            Idx (Idx'First + I) :=
              (if Vw.Mant > 0 then Level_Index (L - 1) else 0);
         else
            Idx (Idx'First + I) := Level_Of (V (V'First + I), Ev, L, Rm, Er);
         end if;
         pragma Loop_Invariant (Snapped <= I + 1);
      end loop;
   end Quantize;

   procedure Normalised_Range
     (Rm : Mantissa; Er : Exponent; Rn : out Mantissa; En : out Exponent)
   is
   begin
      Rn := Rm;
      En := Er;
      while Long_Long_Integer (Rn) * 2 <= 2 ** 30 and then En > Exponent'First
      loop
         Rn := Rn * 2;
         En := En - 1;
         pragma Loop_Invariant (Rn >= Rm and then En <= Er);
      end loop;
   end Normalised_Range;

   procedure Dequantize
     (Idx    : Level_Array;
      Levels : Level_Count_Array;
      Rm     : Mantissa;
      Er     : Exponent;
      M      : out Mantissa_Array;
      E      : out Exponent)
   is
      Rn  : Mantissa;
      Lm1 : Long_Long_Integer;
   begin
      Normalised_Range (Rm, Er, Rn, E);
      M := [others => 0];
      for I in 0 .. Idx'Length - 1 loop
         Lm1 := Long_Long_Integer (Levels (Levels'First + I) - 1);
         --  |Rn * (2j - Lm1)| <= Rn * Lm1, so the result is within +-Rn.
         M (M'First + I) := Mantissa
           (Div_Round_Even
              (Long_Long_Integer (Rn)
               * (2 * Long_Long_Integer (Idx (Idx'First + I)) - Lm1),
               Positive (Lm1)));
      end loop;
   end Dequantize;

   function Product (Levels : Level_Count_Array) return Long_Long_Integer is
      P : Long_Long_Integer := 1;
   begin
      for L of Levels loop
         --  Saturate the product above 2**62 so callers can test it.
         if P > 2 ** 62 / Long_Long_Integer (L) then
            return 2 ** 62 + 1;
         end if;
         P := P * Long_Long_Integer (L);
         pragma Loop_Invariant (P >= 1);
      end loop;
      return P;
   end Product;

   function Pack (Idx : Level_Array; Levels : Level_Count_Array)
     return Long_Long_Integer
   is
      P     : Long_Long_Integer := 0;
      Radix : Long_Long_Integer := 1;
   begin
      for I in 0 .. Idx'Length - 1 loop
         P := P + Long_Long_Integer (Idx (Idx'First + I)) * Radix;
         if I < Idx'Length - 1 then
            Radix := Radix * Long_Long_Integer (Levels (Levels'First + I));
         end if;
      end loop;
      return P;
   end Pack;

end Neuralese.FSQ;
