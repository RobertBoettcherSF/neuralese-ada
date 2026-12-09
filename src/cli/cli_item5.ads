--  Item 5 commands: lens, translator, probe, sae, vocab (CLI edge).
--
--    neuralese vocab check V.txt
--    neuralese lens IN.nlse --unembed W.npy [--dtype T] [--vocab V.txt]
--          [--k K] [--gain G.npy [--gain-plus-one]] [--translator T.nlmx]
--          [--target IDS.txt] [--steps I,J,...] [--json]
--    neuralese translator import A.npy [--bias B.npy] [--transpose] -o T.nlmx
--    neuralese translator apply T.nlmx IN.nlse -o OUT.nlse
--    neuralese probe import W.npy [--bias B.npy] [--names N.txt]
--          [--transpose] -o P.nlmx
--    neuralese probe train STATES LABELS.txt -o P.nlmx [--kind mean|svm]
--          [--seed S] [--split PCT] [--epochs N] [--decay-shift D]
--          [--controls R]
--    neuralese probe apply P.nlmx STATES [--json]
--    neuralese probe eval P.nlmx STATES LABELS.txt [--controls R] [--seed S]
--    neuralese sae import W.npy [--bias B.npy] [--pre-bias P.npy]
--          [--transpose] -o S.nlmx
--    neuralese sae encode S.nlmx IN.nlse [--k K] [--steps I,J] [--json]
--    neuralese translator|probe|sae stats X.nlmx
--    neuralese translator|probe|sae export X.nlmx -o W.npy [--dtype T]
--          [--bias-out B.npy]
--  Writing over an existing file asks "Are you sure?" unless --force.

package Cli_Item5 is

   function Handles (Command : String) return Boolean is
     (Command = "lens" or else Command = "translator"
      or else Command = "probe" or else Command = "sae"
      or else Command = "vocab");

   procedure Run (Command : String);

   procedure Usage;

end Cli_Item5;
