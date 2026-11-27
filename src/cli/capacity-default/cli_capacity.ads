--  Build preset CAPACITY=default: static CLI buffers for up to 64 Mi
--  mantissas (256 MiB). Untouched pages cost no memory.
package Cli_Capacity
  with Pure
is
   Mantissas : constant := 64 * 2 ** 20;
   Name      : constant String := "default";
end Cli_Capacity;
