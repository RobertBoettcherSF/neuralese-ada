--  Neuralese.Rng: SplitMix64, a small seeded integer generator, so the
--  k-means trainer and the tests are reproducible on every platform.

with Interfaces; use Interfaces;

package Neuralese.Rng
  with Pure
is

   procedure Next (State : in out Unsigned_64; Value : out Unsigned_64);

   --  A value in 0 .. N - 1 (Value mod N; the tiny bias is accepted and
   --  documented, it keeps the rule easy to reproduce).
   procedure Below
     (State : in out Unsigned_64; N : Positive; Value : out Natural)
   with Post => Value < N;

end Neuralese.Rng;
