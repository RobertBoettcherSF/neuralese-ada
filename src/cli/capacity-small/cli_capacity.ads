--  Build preset CAPACITY=small: static CLI buffers for up to 1 Mi
--  mantissas (4 MiB), for small machines and the browser-sized tests.
package Cli_Capacity
  with Pure
is
   Mantissas : constant := 2 ** 20;
   Name      : constant String := "small";
end Cli_Capacity;
