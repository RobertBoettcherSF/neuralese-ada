with Ada.Command_Line;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Text_IO;

package body Last_Chance is

   use Ada.Text_IO;

   Max_Frames : constant := 12;

   --  Frames from Exception_Information: lines "0x... Unit at file:line".
   --  Runtime and C frames (no .adb/.ads, or the binder main) are dropped.
   procedure Trace (E : Ada.Exceptions.Exception_Occurrence) is
      Info  : constant String := Ada.Exceptions.Exception_Information (E);
      First : Natural := Info'First;
      Shown : Natural := 0;
   begin
      for I in Info'Range loop
         if Info (I) = ASCII.LF or else I = Info'Last then
            declare
               L  : constant String :=
                 Info (First .. (if Info (I) = ASCII.LF then I - 1 else I));
               At_Pos : constant Natural := Ada.Strings.Fixed.Index (L, " at ");
               Space  : constant Natural := Ada.Strings.Fixed.Index (L, " ");
            begin
               if L'Length > 2 and then L (L'First .. L'First + 1) = "0x"
                 and then At_Pos > 0 and then Space > 0
                 and then (Ada.Strings.Fixed.Index (L, ".adb:") > 0
                           or else Ada.Strings.Fixed.Index (L, ".ads:") > 0)
                 and then Ada.Strings.Fixed.Index (L, "b~") = 0
                 and then Ada.Strings.Fixed.Index (L, "b__") = 0
                 and then Shown < Max_Frames
               then
                  Put_Line (Standard_Error,
                            "  at " & L (Space + 1 .. At_Pos - 1) & " ("
                            & L (At_Pos + 4 .. L'Last) & ")");
                  Shown := Shown + 1;
               end if;
            end;
            First := I + 1;
         end if;
      end loop;
   end Trace;

   function Trace_Wanted return Boolean is
     (Ada.Environment_Variables.Exists ("NEURALESE_TRACE")
      and then Ada.Environment_Variables.Value ("NEURALESE_TRACE") = "1");

   procedure Report (E : Ada.Exceptions.Exception_Occurrence) is
   begin
      Put_Line
        (Standard_Error,
         "neuralese: fatal: " & Ada.Exceptions.Exception_Name (E)
         & " at " & Ada.Exceptions.Exception_Message (E));
      Trace (E);
      Ada.Command_Line.Set_Exit_Status (2);
   end Report;

end Last_Chance;
