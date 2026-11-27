with Ada.Command_Line;
with Ada.Text_IO;

package body Last_Chance is

   procedure Report (E : Ada.Exceptions.Exception_Occurrence) is
      use Ada.Text_IO;
   begin
      Put_Line
        (Standard_Error,
         "neuralese: fatal: " & Ada.Exceptions.Exception_Name (E)
         & " at " & Ada.Exceptions.Exception_Message (E));
      Ada.Command_Line.Set_Exit_Status (2);
   end Report;

end Last_Chance;
