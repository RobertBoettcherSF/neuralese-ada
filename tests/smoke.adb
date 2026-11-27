--  Smoke run with contracts on (-gnata): touches every library unit once.
--  Item 1 has one unit, Neuralese (types and bounds only).

with Ada.Text_IO;
with Neuralese; use Neuralese;

procedure Smoke is
   D : constant Dim_Count := Max_Dim;
   M : constant Mantissa := Mantissa'Last;
   E : constant Exponent := Exponent'First;
   W : constant Wide_Exponent := Wide_Exponent (E) + Wide_Exponent (E);
   S : constant Symbol := Symbol'Last;
begin
   pragma Assert (Version = "0.1");
   pragma Assert (D = 65_536 and Dim_Index'Last = D);
   pragma Assert (Integer (S) = Max_Codes - 1);
   pragma Assert (Step_Index'Last = 4_096 and Vocab_Index'Last = 262_144);
   pragma Assert (Long_Long_Integer (M) = 2 ** 30);
   pragma Assert (W = Wide_Exponent'First);
   --  Worst-case dot term and sum fit Accum (design section 4).
   pragma Assert
     (Long_Long_Integer (M) * Long_Long_Integer (M) / 2 ** Frac_Bits
        * Long_Long_Integer (D) <= Long_Long_Integer (Accum'Last));
   Ada.Text_IO.Put_Line ("smoke: PASS");
end Smoke;
