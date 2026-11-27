package body Neuralese.Codebook is

   function Nearest
     (Codes : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Q : Mantissa_Array; Eq : Exponent) return Symbol
   is
      Best   : Natural := 0;
      Best_D : Wide    := Code_Dist (Codes, Dim, Ec, 0, Q, Eq);
      D      : Wide;
   begin
      for K in 1 .. Count (Codes, Dim) - 1 loop
         D := Code_Dist (Codes, Dim, Ec, K, Q, Eq);
         --  Strictly closer only: ties keep the lower index.
         if Compare (D, Best_D) < 0 then
            Best := K;
            Best_D := D;
         end if;
         pragma Loop_Invariant (Best <= K);
      end loop;
      return Symbol (Best);
   end Nearest;

   procedure Encode
     (Codes   : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Store   : Mantissa_Array; Exps : Exponent_Array;
      Symbols : out Symbol_Array)
   is
   begin
      Symbols := [others => 0];
      for St in Symbols'Range loop
         Symbols (St) :=
           Nearest (Codes, Dim, Ec,
                    Store (St * Dim .. St * Dim + Dim - 1), Exps (St));
      end loop;
   end Encode;

   procedure Decode
     (Codes   : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Symbols : Symbol_Array;
      Store   : out Mantissa_Array; Exps : out Exponent_Array;
      S       : out Status)
   is
      K : constant Positive := Count (Codes, Dim);
      C : Natural;
   begin
      Store := [others => 0];
      Exps := [others => Ec];
      S := (Ok, 0);
      for St in Symbols'Range loop
         C := Natural (Symbols (St));
         if C >= K then
            S := (Bad_Symbol, St);
            return;
         end if;
         Store (St * Dim .. St * Dim + Dim - 1) :=
           Codes (C * Dim .. C * Dim + Dim - 1);
      end loop;
   end Decode;

   procedure Usage
     (Symbols : Symbol_Array; K : Positive; Counts : out Count_Array)
   is
      pragma Unreferenced (K);  --  used by the precondition only
   begin
      Counts := [others => 0];
      for I in Symbols'Range loop
         Counts (Natural (Symbols (I))) := Counts (Natural (Symbols (I))) + 1;
      end loop;
   end Usage;

end Neuralese.Codebook;
