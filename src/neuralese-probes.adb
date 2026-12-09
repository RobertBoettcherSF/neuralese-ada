with Neuralese.Rng;

package body Neuralese.Probes is

   use Interfaces;

   function Classify
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array; Eb : Exponent;
      X : Mantissa_Array; Ex : Exponent) return Class_Id
   is
      Top  : Hit_Array (0 .. 0);
      Fill : Natural := 0;
   begin
      for C in 0 .. Ew'Length - 1 loop
         Offer (Top, Fill, C, Score (W, Dim, Ew, Bias, Eb, C, X, Ex));
      end loop;
      return Top (0).Row;
   end Classify;

   procedure Shuffle (P : in out Index_Array; State : in out Unsigned_64) is
      J : Natural;
      T : Natural;
   begin
      for I in reverse 1 .. P'Length - 1 loop
         Neuralese.Rng.Below (State, I + 1, J);
         T := P (I);
         P (I) := P (J);
         P (J) := T;
      end loop;
   end Shuffle;

   procedure Train_Mean
     (Data    : Mantissa_Array;
      Dim     : Positive;
      E       : Exponent;
      Labels  : Class_Array;
      Use_Rows : Index_Array;
      Classes : Positive;
      W       : out Mantissa_Array;
      Ew      : out Exponent_Array;
      Bias    : out Mantissa_Array;
      Eb      : out Exponent;
      Counts  : out Count_Array;
      Sums    : out Sum_Array;
      BW      : out Wide_Array;
      S       : out Status)
   is
      C  : Class_Id;
      Sq : Wide;
   begin
      W := [others => 0];
      Ew := [others => E];
      Bias := [others => 0];
      Eb := 0;
      Counts := [others => 0];
      Sums := [others => 0];
      BW := [others => (Mant => 0, Exp => 0)];
      S := (Code => Ok, Index => 0);
      for R of Use_Rows loop
         C := Labels (R);
         Counts (C) := Counts (C) + 1;
         for D in 0 .. Dim - 1 loop
            --  |sum| <= Max_Samples * 2**30 = 2**48
            Sums (C * Dim + D) := Sums (C * Dim + D)
              + Long_Long_Integer (Data (R * Dim + D));
         end loop;
      end loop;
      for K in 0 .. Classes - 1 loop
         if Counts (K) = 0 then
            S := (Code => Empty_Class, Index => K);
            return;
         end if;
         for D in 0 .. Dim - 1 loop
            --  a mean of mantissas stays within the mantissa range
            W (K * Dim + D) :=
              Mantissa (Div_Round_Even (Sums (K * Dim + D), Counts (K)));
         end loop;
         Sq := Dot (W (K * Dim .. K * Dim + Dim - 1), E,
                    W (K * Dim .. K * Dim + Dim - 1), E);
         BW (BW'First + K) :=
           (Mant => Accum (-Shift_Right_Even (Long_Long_Integer (Sq.Mant), 1)),
            Exp  => Sq.Exp);
      end loop;
      Pack (BW, Bias, Eb, S);
   end Train_Mean;

   procedure Train_SVM
     (Data     : Mantissa_Array;
      Dim      : Positive;
      E        : Exponent;
      Labels   : Class_Array;
      Use_Rows : Index_Array;
      Classes  : Positive;
      Epochs   : Positive;
      Decay_Shift : Natural;
      Seed     : Unsigned_64;
      W        : out Mantissa_Array;
      Ew       : out Exponent_Array;
      Bias     : out Mantissa_Array;
      Eb       : out Exponent;
      Work     : out Mantissa_Array;
      Order    : out Index_Array;
      Xa, Neg, Tmp : out Mantissa_Array;
      BW       : out Wide_Array;
      Updates  : out Natural;
      S        : out Status)
   is
      N1    : constant Positive := Dim + 1;
      State : Unsigned_64 := Seed;
      Kb    : Natural := 1;
      F     : constant Mantissa :=
        (if Decay_Shift = 0 then 2 ** Frac_Bits
         else Mantissa (2 ** Frac_Bits - 2 ** (Frac_Bits - Decay_Shift)));
      Margin, Sc : Wide;
      Et    : Exponent;
      Lo    : Natural;
      St    : Status;
   begin
      W := [others => 0];
      Ew := [others => E];
      Bias := [others => 0];
      Eb := 0;
      Work := [others => 0];
      Order := [others => 0];
      Xa := [others => 0];
      Neg := [others => 0];
      Tmp := [others => 0];
      BW := [others => (Mant => 0, Exp => 0)];
      Updates := 0;
      S := (Code => Ok, Index => 0);

      --  The bias feature: the largest training mantissa (at least 1).
      for R of Use_Rows loop
         Kb := Natural'Max
           (Kb, Max_Abs (Data (R * Dim .. R * Dim + Dim - 1)));
      end loop;

      for Ep in 1 .. Epochs loop
         for I in Order'Range loop
            Order (I) := Use_Rows (Use_Rows'First + I);
         end loop;
         Shuffle (Order, State);
         for R of Order loop
            Xa (0 .. Dim - 1) := Data (R * Dim .. R * Dim + Dim - 1);
            Xa (Dim) := Mantissa (Kb);
            for D in 0 .. Dim loop
               Neg (D) := -Xa (D);
            end loop;
            Margin := Dot (Xa, E, Xa, E);
            for C in 0 .. Classes - 1 loop
               Lo := C * N1;
               Sc := Dot (Work (Lo .. Lo + Dim), Ew (C), Xa, E);
               if Labels (R) /= C then
                  Sc := (Mant => -Sc.Mant, Exp => Sc.Exp);
               end if;
               if Decay_Shift > 0 then
                  Scale (Work (Lo .. Lo + Dim), Ew (C), F, Tmp, Et, St);
                  Work (Lo .. Lo + Dim) := Tmp;
                  Ew (C) := Et;
               end if;
               if Compare (Sc, Margin) < 0 then
                  if Labels (R) = C then
                     Add (Work (Lo .. Lo + Dim), Ew (C), Xa, E, Tmp, Et, St);
                  else
                     Add (Work (Lo .. Lo + Dim), Ew (C), Neg, E, Tmp, Et, St);
                  end if;
                  if St.Code /= Ok then
                     S := (Code => Exponent_Overflow, Index => C);
                     return;
                  end if;
                  Work (Lo .. Lo + Dim) := Tmp;
                  Ew (C) := Et;
                  Updates := Updates + 1;
               end if;
               Normalise (Work (Lo .. Lo + Dim), Ew (C));
            end loop;
         end loop;
         pragma Loop_Invariant (S.Code = Ok);
      end loop;

      for C in 0 .. Classes - 1 loop
         Lo := C * N1;
         W (C * Dim .. C * Dim + Dim - 1) := Work (Lo .. Lo + Dim - 1);
         BW (BW'First + C) :=
           (Mant => Accum (Shift_Right_Even
                             (Long_Long_Integer (Work (Lo + Dim))
                              * Long_Long_Integer (Kb), Frac_Bits)),
            Exp  => Wide_Exponent (Ew (C)) + Wide_Exponent (E));
      end loop;
      Pack (BW, Bias, Eb, S);
   end Train_SVM;

   procedure Evaluate
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array; Eb : Exponent;
      Data : Mantissa_Array; E : Exponent;
      Labels : Class_Array; Use_Rows : Index_Array;
      Correct : out Natural; Confusion : out Count_Array)
   is
      K : constant Positive := Ew'Length;
      P : Class_Id;
   begin
      Correct := 0;
      Confusion := [others => 0];
      for R of Use_Rows loop
         P := Classify (W, Dim, Ew, Bias, Eb,
                        Data (R * Dim .. R * Dim + Dim - 1), E);
         Confusion (Labels (R) * K + P) := Confusion (Labels (R) * K + P) + 1;
         if P = Labels (R) then
            Correct := Correct + 1;
         end if;
         pragma Loop_Invariant (Correct <= Use_Rows'Length);
      end loop;
   end Evaluate;

end Neuralese.Probes;
