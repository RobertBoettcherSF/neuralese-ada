--  Neuralese.Probes: linear probes (item 5). A probe has one weight row
--  per class (row c has its own exponent Ew (c)) and one bias vector
--  (exponent Eb). The score of class c for a vector X is
--    Dot (W_c, X) + Bias (c)            (Rows.Add_Wide, exact compare)
--  and the predicted class is the best score, ties to the lowest class.
--
--  Two trainers, both integer-only and deterministic:
--  * Class mean (Marks and Tegmark, arXiv 2310.06824): W_c is the mean
--    of the class's rows, rounded half to even; Bias (c) is
--    -1/2 |W_c|**2 (the Dot value halved, half to even), so the best
--    score is the nearest mean up to those roundings.
--  * Hinge SVM: one class against the rest, SplitMix64-seeded order.
--    Each row x is extended by one constant feature Kb (the largest
--    training mantissa) that carries the bias. For each class c with
--    y = +1 (row is class c) or -1: s = Dot (w_c, x); w_c is decayed by
--    (1 - 2**(-Decay_Shift)) (Vectors.Scale; 0 = no decay); then, when
--    y * s < |x|**2 (margin), w_c := w_c + y * x (Vectors.Add). Weights
--    are renormalised (Scaled.Normalise) after every change; nothing is
--    clamped. Rows of one class share no state with another class.
--  All training rows share one exponent E. The caller owns all storage.

with Interfaces;
with Neuralese.Codebook; use Neuralese.Codebook;
with Neuralese.KMeans;   use Neuralese.KMeans;
with Neuralese.Rows;     use Neuralese.Rows;
with Neuralese.Scaled;   use Neuralese.Scaled;
with Neuralese.Vectors;  use Neuralese.Vectors;

package Neuralese.Probes
  with Pure
is

   Max_Samples : constant := 262_144;

   subtype Class_Id is Natural range 0 .. Max_Classes - 1;
   type Class_Array is array (Natural range <>) of Class_Id;
   type Index_Array is array (Natural range <>) of Natural;

   function Valid_Probe
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array) return Boolean
   is (Dim <= Max_Dim and then W'First = 0 and then Ew'First = 0
       and then Bias'First = 0
       and then Ew'Length in 1 .. Max_Classes
       and then Bias'Length = Ew'Length
       and then W'Length = Ew'Length * Dim);

   function Score
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array; Eb : Exponent; C : Natural;
      X : Mantissa_Array; Ex : Exponent) return Wide
   is (Add_Wide (Dot (W (C * Dim .. C * Dim + Dim - 1), Ew (C), X, Ex),
                 As_Wide (Bias (C), Eb)))
   with Pre => Valid_Probe (W, Dim, Ew, Bias) and then C < Ew'Length
               and then X'Length = Dim;

   --  The best class for X; no class scores higher, and no lower class
   --  scores the same.
   function Classify
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array; Eb : Exponent;
      X : Mantissa_Array; Ex : Exponent) return Class_Id
   with
     Pre  => Valid_Probe (W, Dim, Ew, Bias) and then X'Length = Dim,
     Post => Classify'Result < Ew'Length
             and then (for all C in 0 .. Ew'Length - 1 =>
                         not Better
                           ((Row => C,
                             Score => Score (W, Dim, Ew, Bias, Eb, C, X, Ex)),
                            (Row => Classify'Result,
                             Score => Score (W, Dim, Ew, Bias, Eb,
                                             Classify'Result, X, Ex))));

   --  Fisher-Yates shuffle driven by SplitMix64: for I from the last
   --  position down to 1, swap P (I) with P (J), J = Rng.Below (I + 1).
   procedure Shuffle (P : in out Index_Array; State : in out Interfaces.Unsigned_64)
   with Pre => P'First = 0;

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
   with
     Pre  => Dim <= Max_Dim and then Classes <= Max_Classes
             and then Data'First = 0 and then Labels'First = 0
             and then Data'Length mod Dim = 0
             and then Data'Length / Dim <= Max_Samples
             and then Labels'Length = Data'Length / Dim
             and then Use_Rows'Length in 1 .. Max_Samples
             and then (for all R of Use_Rows => R < Labels'Length)
             and then (for all L of Labels => L < Classes)
             and then W'First = 0 and then W'Length = Classes * Dim
             and then Ew'First = 0 and then Ew'Length = Classes
             and then Bias'First = 0 and then Bias'Length = Classes
             and then Counts'First = 0 and then Counts'Length = Classes
             and then Sums'First = 0 and then Sums'Length = Classes * Dim
             and then BW'Length = Classes,
     Post => (if S.Code = Ok then Valid_Probe (W, Dim, Ew, Bias)
              else S.Code in Empty_Class | Exponent_Overflow);

   procedure Train_SVM
     (Data     : Mantissa_Array;
      Dim      : Positive;
      E        : Exponent;
      Labels   : Class_Array;
      Use_Rows : Index_Array;
      Classes  : Positive;
      Epochs   : Positive;
      Decay_Shift : Natural;
      Seed     : Interfaces.Unsigned_64;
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
   with
     Pre  => Dim < Max_Dim and then Classes <= Max_Classes
             and then Epochs <= 1_000 and then Decay_Shift <= 16
             and then Data'First = 0 and then Labels'First = 0
             and then Data'Length mod Dim = 0
             and then Data'Length / Dim <= Max_Samples
             and then Labels'Length = Data'Length / Dim
             and then Use_Rows'Length in 1 .. Max_Samples
             and then (for all R of Use_Rows => R < Labels'Length)
             and then (for all L of Labels => L < Classes)
             and then W'First = 0 and then W'Length = Classes * Dim
             and then Ew'First = 0 and then Ew'Length = Classes
             and then Bias'First = 0 and then Bias'Length = Classes
             and then Work'First = 0
             and then Work'Length = Classes * (Dim + 1)
             and then Order'First = 0 and then Order'Length = Use_Rows'Length
             and then Xa'First = 0 and then Xa'Length = Dim + 1
             and then Neg'First = 0 and then Neg'Length = Dim + 1
             and then Tmp'First = 0 and then Tmp'Length = Dim + 1
             and then BW'Length = Classes,
     Post => (if S.Code = Ok then Valid_Probe (W, Dim, Ew, Bias)
              else S.Code = Exponent_Overflow);

   --  Correct = rows of Use_Rows whose predicted class equals the label;
   --  Confusion (label * Classes + predicted) counts every row.
   procedure Evaluate
     (W : Mantissa_Array; Dim : Positive; Ew : Exponent_Array;
      Bias : Mantissa_Array; Eb : Exponent;
      Data : Mantissa_Array; E : Exponent;
      Labels : Class_Array; Use_Rows : Index_Array;
      Correct : out Natural; Confusion : out Count_Array)
   with
     Pre  => Valid_Probe (W, Dim, Ew, Bias)
             and then Data'First = 0 and then Labels'First = 0
             and then Data'Length mod Dim = 0
             and then Data'Length / Dim <= Max_Samples
             and then Labels'Length = Data'Length / Dim
             and then Use_Rows'Length <= Max_Samples
             and then (for all R of Use_Rows => R < Labels'Length)
             and then (for all L of Labels => L < Ew'Length)
             and then Confusion'First = 0
             and then Confusion'Length = Ew'Length * Ew'Length,
     Post => Correct <= Use_Rows'Length;

end Neuralese.Probes;
