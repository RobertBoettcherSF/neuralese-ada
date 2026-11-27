--  Neuralese.Codebook: vector quantization against a codebook.
--  A codebook is K codes of Dim mantissas each, stored row after row in
--  one Mantissa_Array, with one shared exponent Ec. Code k occupies
--  Codes (Codes'First + k * Dim .. Codes'First + (k + 1) * Dim - 1).
--  Nearest is exact: squared distances are compared as Wide values, so
--  vectors and codebooks with different exponents compare correctly.
--  Ties go to the lowest code index.

with Neuralese.Scaled;  use Neuralese.Scaled;
with Neuralese.Vectors; use Neuralese.Vectors;

package Neuralese.Codebook
  with Pure
is

   type Symbol_Array is array (Natural range <>) of Symbol;
   type Count_Array is array (Natural range <>) of Natural;

   --  Codes holds K whole codes of Dim each.
   function Valid_Book (Codes : Mantissa_Array; Dim : Positive)
     return Boolean
   is (Dim <= Max_Dim
       and then Codes'Length >= Dim
       and then Codes'Length mod Dim = 0
       and then Codes'Length / Dim <= Max_Codes
       and then Codes'First = 0);

   function Count (Codes : Mantissa_Array; Dim : Positive) return Positive
   is (Codes'Length / Dim)
   with Pre => Valid_Book (Codes, Dim);

   function Code_Dist
     (Codes : Mantissa_Array; Dim : Positive; Ec : Exponent; K : Natural;
      Q : Mantissa_Array; Eq : Exponent) return Wide
   is (Sq_Distance (Codes (K * Dim .. K * Dim + Dim - 1), Ec, Q, Eq))
   with Pre => Valid_Book (Codes, Dim) and then K < Count (Codes, Dim)
               and then Q'Length = Dim;

   --  Index of the code closest to Q (squared Euclidean distance).
   function Nearest
     (Codes : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Q : Mantissa_Array; Eq : Exponent) return Symbol
   with
     Pre  => Valid_Book (Codes, Dim) and then Q'Length = Dim,
     Post =>
       Natural (Nearest'Result) < Count (Codes, Dim)
       --  no code is closer, and no lower index is as close
       and then (for all K in 0 .. Count (Codes, Dim) - 1 =>
                   Compare (Code_Dist (Codes, Dim, Ec, K, Q, Eq),
                            Code_Dist (Codes, Dim, Ec,
                                       Natural (Nearest'Result), Q, Eq))
                   >= (if K < Natural (Nearest'Result) then 1 else 0));

   --  Symbols (s) = Nearest code for step s of Store (Dim per step,
   --  exponent Exps (s)).
   procedure Encode
     (Codes   : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Store   : Mantissa_Array; Exps : Exponent_Array;
      Symbols : out Symbol_Array)
   with
     Pre  => Valid_Book (Codes, Dim)
             and then Exps'First = 0 and then Store'First = 0
             and then Symbols'First = 0
             and then Exps'Length = Symbols'Length
             and then Exps'Length <= Max_Steps
             and then Store'Length = Exps'Length * Dim,
     Post => (for all S of Symbols => Natural (S) < Count (Codes, Dim));

   --  Step s of Store becomes code Symbols (s); every step gets Ec.
   --  A symbol not below K is Bad_Symbol (S.Index = its step).
   procedure Decode
     (Codes   : Mantissa_Array; Dim : Positive; Ec : Exponent;
      Symbols : Symbol_Array;
      Store   : out Mantissa_Array; Exps : out Exponent_Array;
      S       : out Status)
   with
     Pre  => Valid_Book (Codes, Dim)
             and then Symbols'First = 0 and then Exps'First = 0
             and then Store'First = 0
             and then Exps'Length = Symbols'Length
             and then Symbols'Length <= Max_Steps
             and then Store'Length = Symbols'Length * Dim,
     Post => (if S.Code = Ok then
                (for all E of Exps => E = Ec)
              else S.Code = Bad_Symbol and then S.Index < Symbols'Length);

   --  Usage (k) = how many symbols equal k. Symbols must be below K.
   procedure Usage
     (Symbols : Symbol_Array; K : Positive; Counts : out Count_Array)
   with
     Pre  => Counts'First = 0 and then Counts'Length = K
             and then K <= Max_Codes
             and then (for all S of Symbols => Natural (S) < K),
     Post => (for all C of Counts => C <= Symbols'Length);

end Neuralese.Codebook;
