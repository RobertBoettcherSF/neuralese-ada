--  Last-chance report for the native CLI (D-003): exception name and
--  message, which carries file and line, to standard error.

with Ada.Exceptions;

package Last_Chance is

   procedure Report (E : Ada.Exceptions.Exception_Occurrence);

end Last_Chance;
