--  Last-chance report for the native CLI (D-003): exception name and
--  message, which carries file and line, to standard error, followed by
--  a compact symbolic stack trace (Ada frames only; the binder stores
--  tracebacks with -Es and the code is built with -g).
--  Trace prints the same frames for a data or usage error when the
--  environment variable NEURALESE_TRACE is 1.

with Ada.Exceptions;

package Last_Chance is

   procedure Report (E : Ada.Exceptions.Exception_Occurrence);

   procedure Trace (E : Ada.Exceptions.Exception_Occurrence);

   function Trace_Wanted return Boolean;

end Last_Chance;
