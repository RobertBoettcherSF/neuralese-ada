package body Neuralese.Floats is

   use Interfaces;

   type Class is (Zero, Finite, Inf, NaN);

   type Layout is record
      Exp_Bits  : Positive;
      Frac_Bits : Positive;
      Bias      : Positive;
   end record;

   function Layout_Of (Kind : Dtype) return Layout is
     (case Kind is
        when BF16 => (Exp_Bits => 8,  Frac_Bits => 7,  Bias => 127),
        when F16  => (Exp_Bits => 5,  Frac_Bits => 10, Bias => 15),
        when F32  => (Exp_Bits => 8,  Frac_Bits => 23, Bias => 127),
        when F64  => (Exp_Bits => 11, Frac_Bits => 52, Bias => 1023));

   subtype Significand is Long_Long_Integer range 0 .. 2 ** 53;

   --  value = (-1)**Neg * Sig * 2**Exp2
   procedure Decode
     (Kind : Dtype; B : Unsigned_64;
      C : out Class; Neg : out Boolean; Sig : out Significand;
      Exp2 : out Integer)
   is
      L     : constant Layout := Layout_Of (Kind);
      F     : constant Natural := L.Frac_Bits;
      E_Max : constant Unsigned_64 := Shift_Left (1, L.Exp_Bits) - 1;
      Ex    : constant Unsigned_64 := Shift_Right (B, F) and E_Max;
      Fr    : constant Unsigned_64 := B and (Shift_Left (1, F) - 1);
   begin
      Neg := (Shift_Right (B, Width (Kind) - 1) and 1) = 1;
      if Ex = E_Max then
         C := (if Fr = 0 then Inf else NaN);
         Sig := 0;
         Exp2 := 0;
      elsif Ex = 0 then
         Sig := Significand (Fr);
         Exp2 := 1 - L.Bias - F;
         C := (if Fr = 0 then Zero else Finite);
      else
         Sig := Significand (Fr) + 2 ** F;
         Exp2 := Integer (Ex) - L.Bias - F;
         C := Finite;
      end if;
   end Decode;

   function Bit_Length (X : Long_Long_Integer) return Natural is
      N : Natural := 0;
      V : Long_Long_Integer := X;
   begin
      while V > 0 loop
         V := V / 2;
         N := N + 1;
         pragma Loop_Invariant (N <= 63);
      end loop;
      return N;
   end Bit_Length;

   --  Mantissa of Sig * 2**Exp2 at exponent E, rounded half to even;
   --  Fits is False when it exceeds Mantissa_Bound; Exact is False when
   --  nonzero low bits were rounded away.
   procedure To_Mantissa
     (Sig : Significand; Exp2 : Integer; E : Integer;
      V : out Long_Long_Integer; Fits : out Boolean; Exact : out Boolean)
   is
      Sh : constant Integer := Exp2 - E + Frac_Bits;
   begin
      Exact := True;
      if Sig = 0 then
         V := 0;
         Fits := True;
      elsif Sh >= 0 then
         if Bit_Length (Sig) + Sh > 31 then
            V := 0;
            Fits := False;
         else
            V := Sig * 2 ** Sh;
            Fits := V <= Mantissa_Bound;
         end if;
      else
         V := Shift_Right_Even (Sig, -Sh);
         Fits := V <= Mantissa_Bound;
         Exact := -Sh < 63 and then Sig mod 2 ** (-Sh) = 0;
      end if;
   end To_Mantissa;

   procedure Convert
     (Kind : Dtype; Bits : Bits_Array; E : Exponent;
      M : out Mantissa_Array; Flushed, Rounded : out Natural; S : out Status)
   is
      C     : Class;
      Neg   : Boolean;
      Sig   : Significand;
      Exp2  : Integer;
      V     : Long_Long_Integer;
      Fits  : Boolean;
      Exact : Boolean;
   begin
      M := [others => 0];
      Flushed := 0;
      Rounded := 0;
      for K in 0 .. Bits'Length - 1 loop
         Decode (Kind, Bits (Bits'First + K), C, Neg, Sig, Exp2);
         case C is
            when NaN =>
               S := (Code => Not_A_Number, Index => K);
               return;
            when Inf =>
               S := (Code => Infinite, Index => K);
               return;
            when Zero =>
               null;
            when Finite =>
               To_Mantissa (Sig, Exp2, Integer (E), V, Fits, Exact);
               if not Fits then
                  S := (Code => Out_Of_Range, Index => K);
                  return;
               end if;
               if V = 0 then
                  Flushed := Flushed + 1;
               end if;
               if not Exact then
                  Rounded := Rounded + 1;
               end if;
               M (M'First + K) := Mantissa (if Neg then -V else V);
         end case;
         pragma Loop_Invariant (Flushed <= Rounded and then Rounded <= K + 1);
      end loop;
      S := (Code => Ok, Index => 0);
   end Convert;

   procedure Import
     (Kind    : Dtype;
      Bits    : Bits_Array;
      M       : out Mantissa_Array;
      E       : out Exponent;
      Flushed : out Natural;
      Rounded : out Natural;
      S       : out Status)
   is
      C    : Class;
      Neg  : Boolean;
      Sig  : Significand;
      Exp2 : Integer;
      Need : Integer := Integer (Exponent'First);
      Ei   : Integer;
      V    : Long_Long_Integer;
      Fits : Boolean;
      Ex   : Boolean;
   begin
      M := [others => 0];
      E := Exponent'First;
      Flushed := 0;
      Rounded := 0;
      --  Pass 1: the smallest exponent each element needs; NaN/Inf stop.
      for K in 0 .. Bits'Length - 1 loop
         Decode (Kind, Bits (Bits'First + K), C, Neg, Sig, Exp2);
         case C is
            when NaN =>
               S := (Code => Not_A_Number, Index => K);
               return;
            when Inf =>
               S := (Code => Infinite, Index => K);
               return;
            when Zero =>
               null;
            when Finite =>
               --  Sig * 2**(30 - L) < 2**30 at Ei = Exp2 + 16 + L - 30;
               --  one step lower can still fit (powers of two, rounding).
               Ei := Exp2 + Frac_Bits + Bit_Length (Sig) - 30;
               To_Mantissa (Sig, Exp2, Ei - 1, V, Fits, Ex);
               if Fits then
                  Ei := Ei - 1;
               end if;
               if Ei > Integer (Exponent'Last) then
                  S := (Code => Out_Of_Range, Index => K);
                  return;
               end if;
               Need := Integer'Max (Need, Ei);
         end case;
      end loop;
      E := Exponent (Need);
      --  Pass 2: convert at that exponent (every element fits).
      Convert (Kind, Bits, E, M, Flushed, Rounded, S);
   end Import;

   procedure Import_Fixed
     (Kind    : Dtype;
      Bits    : Bits_Array;
      E       : Exponent;
      M       : out Mantissa_Array;
      Flushed : out Natural;
      Rounded : out Natural;
      S       : out Status)
   is
   begin
      Convert (Kind, Bits, E, M, Flushed, Rounded, S);
   end Import_Fixed;

   procedure Export
     (Kind    : Dtype;
      M       : Mantissa_Array;
      E       : Exponent;
      Bits    : out Bits_Array;
      Flushed : out Natural;
      S       : out Status)
   is
      L     : constant Layout := Layout_Of (Kind);
      F     : constant Natural := L.Frac_Bits;
      P     : constant Positive := F + 1;
      E_Min : constant Integer := 1 - L.Bias;
      E_Max : constant Integer := L.Bias;
      E2    : constant Integer := Integer (E) - Frac_Bits;
      Mag   : Long_Long_Integer;
      Len   : Natural;
      X     : Integer;
      Sig   : Long_Long_Integer;
      Sh    : Integer;
      Sign  : Unsigned_64;
   begin
      Bits := [others => 0];
      Flushed := 0;
      for K in 0 .. M'Length - 1 loop
         Mag := abs Long_Long_Integer (M (M'First + K));
         Sign := (if M (M'First + K) < 0
                  then Shift_Left (1, Width (Kind) - 1) else 0);
         if Mag /= 0 then
            Len := Bit_Length (Mag);
            X := Len - 1 + E2;
            if X > E_Max then
               S := (Code => Too_Large, Index => K);
               return;
            end if;
            if X >= E_Min then
               Sh := Len - P;
               if Sh > 0 then
                  Sig := Shift_Right_Even (Mag, Sh);
                  if Sig = 2 ** P then
                     Sig := 2 ** (P - 1);
                     X := X + 1;
                     if X > E_Max then
                        S := (Code => Too_Large, Index => K);
                        return;
                     end if;
                  end if;
               else
                  Sig := Mag * 2 ** (-Sh);
               end if;
               Bits (Bits'First + K) := Sign
                 or Shift_Left (Unsigned_64 (X + L.Bias), F)
                 or Unsigned_64 (Sig - 2 ** F);
            else
               --  Subnormal: quantum 2**(E_Min - F). Sig = 2**F encodes the
               --  smallest normal value, as IEEE bit patterns do.
               Sh := (E_Min - F) - E2;
               Sig := (if Sh > 0 then Shift_Right_Even (Mag, Sh)
                       else Mag * 2 ** (-Sh));
               if Sig = 0 then
                  Flushed := Flushed + 1;
               end if;
               Bits (Bits'First + K) := Sign or Unsigned_64 (Sig);
            end if;
         end if;
         pragma Loop_Invariant (Flushed <= K + 1);
      end loop;
      S := (Code => Ok, Index => 0);
   end Export;

end Neuralese.Floats;
