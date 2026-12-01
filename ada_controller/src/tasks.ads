with Ada.Real_Time; use Ada.Real_Time;

package Tasks is
   procedure Background;
private
   Start_Time     : constant Time := Clock;
   Line_Threshold : constant Integer :=
     570; -- This was determined through manual calibration
end Tasks;
