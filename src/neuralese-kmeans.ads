--  Neuralese.KMeans: seeded k-means (Lloyd) on integer mantissas.
--  All N data rows share one exponent (the caller rescales them first),
--  so the codebook gets that exponent too.
--  Start: K distinct rows picked by a partial Fisher-Yates shuffle
--  driven by SplitMix64 (Neuralese.Rng) from Seed.
--  Each iteration: assign every row to its nearest code (ties to the
--  lowest index, Codebook.Nearest), then set each code to the mean of
--  its rows, rounded half to even. A code with no rows keeps its value
--  and is counted in Empty. Stops early when no assignment changes.
--  The caller owns all work arrays (no heap).

with Interfaces;
with Neuralese.Scaled;   use Neuralese.Scaled;
with Neuralese.Codebook; use Neuralese.Codebook;

package Neuralese.KMeans
  with Pure
is

   Max_Rows : constant := 2 ** 24;

   type Sum_Array is array (Natural range <>) of Long_Long_Integer;

   type Result is record
      Iterations : Natural := 0;  --  assignment passes run
      Changed    : Natural := 0;  --  rows that moved in the last pass
      Empty      : Natural := 0;  --  codes left with no rows
   end record;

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
   with
     Pre  => Dim <= Max_Dim and then K <= Max_Codes
             and then Data'First = 0 and then Codes'First = 0
             and then Assign'First = 0 and then Perm'First = 0
             and then Counts'First = 0 and then Sums'First = 0
             and then Data'Length mod Dim = 0
             and then Data'Length / Dim in K .. Max_Rows
             and then Codes'Length = K * Dim
             and then Assign'Length = Data'Length / Dim
             and then Perm'Length = Data'Length / Dim
             and then Counts'Length = K
             and then Sums'Length = Dim,
     Post => R.Iterations in 1 .. Iters
             and then R.Empty <= K
             and then (for all A of Assign => Natural (A) < K);

end Neuralese.KMeans;
