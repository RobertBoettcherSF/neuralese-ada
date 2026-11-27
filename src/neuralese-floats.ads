--  Neuralese.Floats: exact import and export of IEEE-style bit patterns
--  (bfloat16, binary16, binary32, binary64) to and from block floating
--  point vectors. Integer arithmetic only; rounding is half to even.
--
--  Import picks, per vector, the smallest exponent E that keeps every
--  mantissa within +-Mantissa_Bound, or uses a fixed E. NaN and Inf are
--  errors. Elements too small for E become 0 and are counted (Flushed);
--  nonzero elements whose low bits were rounded away are counted too
--  (Rounded, which includes Flushed).
--  Every finite bf16, f16 and f32 value imported alone round-trips
--  exactly (negative zero becomes +0).

with Interfaces;
with Neuralese.Scaled; use Neuralese.Scaled;

package Neuralese.Floats
  with Pure
is

   type Dtype is (BF16, F16, F32, F64);

   use type Interfaces.Unsigned_64;

   type Bits_Array is array (Natural range <>) of Interfaces.Unsigned_64;

   function Width (Kind : Dtype) return Positive is
     (case Kind is
        when BF16 | F16 => 16,
        when F32        => 32,
        when F64        => 64);

   function Bytes (Kind : Dtype) return Positive is (Width (Kind) / 8);

   function Fits_Width (Kind : Dtype; B : Interfaces.Unsigned_64) return Boolean
   is (Width (Kind) = 64
       or else B < Interfaces.Shift_Left (1, Width (Kind)));

   procedure Import
     (Kind    : Dtype;
      Bits    : Bits_Array;
      M       : out Mantissa_Array;
      E       : out Exponent;
      Flushed : out Natural;
      Rounded : out Natural;
      S       : out Status)
   with
     Pre  => M'Length = Bits'Length and then Bits'Length <= Max_Dim
             and then (for all I in Bits'Range => Fits_Width (Kind, Bits (I))),
     Post =>
       (if S.Code = Ok then Flushed <= Rounded and then Rounded <= M'Length
        else S.Code in Not_A_Number | Infinite | Out_Of_Range
             and then S.Index < Bits'Length);

   --  As Import, with a caller-chosen exponent. A value that does not fit
   --  is Out_Of_Range.
   procedure Import_Fixed
     (Kind    : Dtype;
      Bits    : Bits_Array;
      E       : Exponent;
      M       : out Mantissa_Array;
      Flushed : out Natural;
      Rounded : out Natural;
      S       : out Status)
   with
     Pre  => M'Length = Bits'Length and then Bits'Length <= Max_Dim
             and then (for all I in Bits'Range => Fits_Width (Kind, Bits (I))),
     Post =>
       (if S.Code = Ok then Flushed <= Rounded and then Rounded <= M'Length
        else S.Code in Not_A_Number | Infinite | Out_Of_Range
             and then S.Index < Bits'Length);

   --  Bits (I) = M (I) * 2 ** (E - Frac_Bits) rounded to Kind. Too large
   --  for Kind is Too_Large; nonzero values that round to zero keep their
   --  sign and are counted in Flushed.
   procedure Export
     (Kind    : Dtype;
      M       : Mantissa_Array;
      E       : Exponent;
      Bits    : out Bits_Array;
      Flushed : out Natural;
      S       : out Status)
   with
     Pre  => Bits'Length = M'Length and then M'Length <= Max_Dim,
     Post =>
       (if S.Code = Ok then
          Flushed <= M'Length
          and then (for all I in Bits'Range => Fits_Width (Kind, Bits (I)))
        else S.Code = Too_Large and then S.Index < M'Length);

end Neuralese.Floats;
