--  neuralese: command-line tool. Item 1 has only --version and --help.
--  --test-last-chance raises on purpose so the smoke test can check
--  that a failure reports file and line.

with Ada.Command_Line;
with Ada.Text_IO;
with Last_Chance;
with Neuralese;

procedure Neuralese_Cli is
   use Ada.Command_Line;
   use Ada.Text_IO;

   procedure Usage is
   begin
      Put_Line ("usage: neuralese --version | --help");
   end Usage;

begin
   if Argument_Count /= 1 then
      Usage;
      Set_Exit_Status (1);
   elsif Argument (1) = "--version" then
      Put_Line ("neuralese-ada v" & Neuralese.Version);
   elsif Argument (1) = "--help" then
      Usage;
   elsif Argument (1) = "--test-last-chance" then
      raise Program_Error;
   else
      Put_Line (Standard_Error, "unknown command: " & Argument (1));
      Usage;
      Set_Exit_Status (1);
   end if;
exception
   when E : others =>
      Last_Chance.Report (E);
end Neuralese_Cli;
