package body Neuralese.Rng is

   procedure Next (State : in out Unsigned_64; Value : out Unsigned_64) is
      Z : Unsigned_64;
   begin
      State := State + 16#9E37_79B9_7F4A_7C15#;
      Z := State;
      Z := (Z xor Shift_Right (Z, 30)) * 16#BF58_476D_1CE4_E5B9#;
      Z := (Z xor Shift_Right (Z, 27)) * 16#94D0_49BB_1331_11EB#;
      Value := Z xor Shift_Right (Z, 31);
   end Next;

   procedure Below
     (State : in out Unsigned_64; N : Positive; Value : out Natural)
   is
      V : Unsigned_64;
   begin
      Next (State, V);
      Value := Natural (V mod Unsigned_64 (N));
   end Below;

end Neuralese.Rng;
