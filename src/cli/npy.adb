with Ada.Strings.Fixed;

package body Npy is

   Magic : constant Stream_Element_Array :=
     [16#93#, Character'Pos ('N'), Character'Pos ('U'), Character'Pos ('M'),
      Character'Pos ('P'), Character'Pos ('Y')];

   function Is_Npy (Buf : Stream_Element_Array) return Boolean is
     (Buf'Length >= 10
      and then Buf (Buf'First .. Buf'First + 5) = Magic);

   procedure Parse
     (Buf   : Stream_Element_Array;
      Info  : out Npy_Info;
      Error : out String;
      Error_Last : out Natural)
   is
      procedure Fail (Msg : String) is
         N : constant Natural := Natural'Min (Msg'Length, Error'Length);
      begin
         Error (Error'First .. Error'First + N - 1) :=
           Msg (Msg'First .. Msg'First + N - 1);
         Error_Last := Error'First + N - 1;
         Info.Ok := False;
      end Fail;

      Major : Stream_Element;
      Len   : Stream_Element_Offset;
      Start : Stream_Element_Offset;
   begin
      Info := (others => <>);
      Error := [others => ' '];
      Error_Last := Error'First - 1;
      if not Is_Npy (Buf) then
         Fail ("not a .npy file");
         return;
      end if;
      Major := Buf (Buf'First + 6);
      if Major = 1 then
         Len := Stream_Element_Offset (Buf (Buf'First + 8))
           + 256 * Stream_Element_Offset (Buf (Buf'First + 9));
         Start := Buf'First + 10;
      elsif Major in 2 .. 3 and then Buf'Length >= 12 then
         Len := 0;
         for K in reverse 0 .. 3 loop
            Len := Len * 256
              + Stream_Element_Offset (Buf (Buf'First + 8 + Stream_Element_Offset (K)));
         end loop;
         Start := Buf'First + 12;
      else
         Fail (".npy version not supported");
         return;
      end if;
      if Start + Len - 1 > Buf'Last then
         Fail (".npy header is truncated");
         return;
      end if;

      declare
         H : String (1 .. Natural (Len));
         use Ada.Strings.Fixed;
         P, Q : Natural;
      begin
         for K in H'Range loop
            H (K) := Character'Val (Buf (Start + Stream_Element_Offset (K) - 1));
         end loop;

         P := Index (H, "'descr'");
         if P = 0 then
            Fail (".npy header has no descr");
            return;
         end if;
         P := Index (H, "'", P + 7);
         if P = 0 or else P + 4 > H'Last or else H (P + 4) /= ''' then
            Fail (".npy descr must be a 3-character type such as '<f4'");
            return;
         end if;
         Info.Descr := H (P + 1 .. P + 3);

         P := Index (H, "'fortran_order'");
         if P = 0 or else Index (H, "True", P) in P + 1 .. P + 20 then
            Fail (".npy data must be C order (fortran_order False)");
            return;
         end if;

         P := Index (H, "'shape'");
         if P = 0 then
            Fail (".npy header has no shape");
            return;
         end if;
         P := Index (H, "(", P);
         Q := Index (H, ")", P);
         if P = 0 or else Q = 0 then
            Fail (".npy shape is malformed");
            return;
         end if;
         declare
            Axes  : Natural := 0;
            Total : Long_Long_Integer := 1;
            Last  : Long_Long_Integer := 0;
            Num   : Long_Long_Integer := -1;
         begin
            for K in P + 1 .. Q loop
               if K < Q and then H (K) in '0' .. '9' then
                  Num := (if Num < 0 then 0 else Num) * 10
                    + (Character'Pos (H (K)) - Character'Pos ('0'));
                  if Num > 2 ** 40 then
                     Fail (".npy shape is too large");
                     return;
                  end if;
               elsif Num >= 0 then
                  if Axes > 0 then
                     Total := Total * Last;
                     if Total > 2 ** 40 then
                        Fail (".npy shape is too large");
                        return;
                     end if;
                  end if;
                  Last := Num;
                  Axes := Axes + 1;
                  Num := -1;
               end if;
            end loop;
            if Axes = 0 then
               Fail (".npy array must have at least one axis");
               return;
            end if;
            Info.Steps := Total;
            Info.Dim := Last;
         end;
      end;
      Info.Data_Offset := Start + Len;
      Info.Ok := True;
   end Parse;

   function Header (Descr : String; Steps, Dim : Natural)
     return Stream_Element_Array
   is
      function Img (N : Natural) return String is
        (Ada.Strings.Fixed.Trim (Natural'Image (N), Ada.Strings.Left));
      Dict : constant String :=
        "{'descr': '" & Descr & "', 'fortran_order': False, 'shape': ("
        & Img (Steps) & ", " & Img (Dim) & "), }";
      Pad  : constant Natural := (64 - (10 + Dict'Length + 1) mod 64) mod 64;
      Text : constant String := Dict & [1 .. Pad => ' '] & ASCII.LF;
      R    : Stream_Element_Array (0 .. Stream_Element_Offset (10 + Text'Length) - 1);
   begin
      R (0 .. 5) := Magic;
      R (6) := 1;
      R (7) := 0;
      R (8) := Stream_Element (Text'Length mod 256);
      R (9) := Stream_Element (Text'Length / 256);
      for K in Text'Range loop
         R (Stream_Element_Offset (9 + K - Text'First + 1)) :=
           Character'Pos (Text (K));
      end loop;
      return R;
   end Header;

end Npy;
