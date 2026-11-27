with Neuralese.Rng;

package body Neuralese.KMeans is

   procedure Train
     (Data   : Mantissa_Array;
      Dim    : Positive;
      E      : Exponent;
      K      : Positive;
      Iters  : Positive;
      Seed   : Interfaces.Unsigned_64;
      Codes  : out Mantissa_Array;
      Assign : out Symbol_Array;
      Perm   : out Count_Array;
      Counts : out Count_Array;
      Sums   : out Sum_Array;
      R      : out Result)
   is
      N     : constant Positive := Data'Length / Dim;
      State : Interfaces.Unsigned_64 := Seed;
      J, T  : Natural;
      Sym   : Symbol;
   begin
      Codes := [others => 0];
      Assign := [others => 0];
      Counts := [others => 0];
      Sums := [others => 0];
      R := (others => <>);

      --  Start: K distinct rows (partial Fisher-Yates).
      for I in Perm'Range loop
         Perm (I) := I;
      end loop;
      for I in 0 .. K - 1 loop
         Neuralese.Rng.Below (State, N - I, J);
         J := I + J;
         T := Perm (I);
         Perm (I) := Perm (J);
         Perm (J) := T;
         Codes (I * Dim .. I * Dim + Dim - 1) :=
           Data (Perm (I) * Dim .. Perm (I) * Dim + Dim - 1);
      end loop;

      for It in 1 .. Iters loop
         --  Assign.
         R.Iterations := It;
         R.Changed := 0;
         for Row in 0 .. N - 1 loop
            Sym := Nearest (Codes, Dim, E,
                            Data (Row * Dim .. Row * Dim + Dim - 1), E);
            if It = 1 or else Sym /= Assign (Row) then
               R.Changed := R.Changed + 1;
            end if;
            Assign (Row) := Sym;
            pragma Loop_Invariant (R.Changed <= Row + 1);
         end loop;
         exit when It > 1 and then R.Changed = 0;

         --  Update: each code becomes the mean of its rows.
         Counts := [others => 0];
         for Row in 0 .. N - 1 loop
            Counts (Natural (Assign (Row))) :=
              Counts (Natural (Assign (Row))) + 1;
         end loop;
         R.Empty := 0;
         for C in 0 .. K - 1 loop
            if Counts (C) = 0 then
               R.Empty := R.Empty + 1;
            else
               Sums := [others => 0];
               for Row in 0 .. N - 1 loop
                  if Natural (Assign (Row)) = C then
                     for D in 0 .. Dim - 1 loop
                        --  |sum| <= Max_Rows * 2**30 = 2**54
                        Sums (D) := Sums (D)
                          + Long_Long_Integer (Data (Row * Dim + D));
                     end loop;
                  end if;
               end loop;
               for D in 0 .. Dim - 1 loop
                  --  a mean of mantissas is within the mantissa range
                  Codes (C * Dim + D) :=
                    Mantissa (Div_Round_Even (Sums (D), Counts (C)));
               end loop;
            end if;
            pragma Loop_Invariant (R.Empty <= C + 1);
         end loop;
      end loop;
   end Train;

end Neuralese.KMeans;
