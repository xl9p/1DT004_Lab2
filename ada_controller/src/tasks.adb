with Ada.Text_IO;   use Ada.Text_IO;
with Ada.Real_Time; use Ada.Real_Time;
with System;

with Webots_API; use Webots_API;

package body Tasks is
   -------------
   --  Tasks  --
   -------------
   type EventID is
     (UpPressed,
      DownPressed,
      LeftPressed,
      RightPressed,
      UpReleased,
      DownReleased,
      LeftReleased,
      RightReleased,
      LineDetected,   -- LS2 went from white to black
      LineLost);      -- LS2 went from black back to white

   type Direction is (None, Forward, Backward);

   protected Event is
      entry Wait (id : out EventID);
      procedure Signal (id : in EventID);
   private
      pragma Priority (System.Priority'Last);
      current_id : EventID;
      signalled  : Boolean := false;
      -- A fifo ring buffer for events, so we can queue them up?
   end Event;
   protected body Event is
      entry Wait (id : out EventID) when Signalled is
      begin
         id := current_id;
         signalled := false;
      end Wait;
      procedure Signal (id : in EventID) is
      begin
         current_id := id;
         signalled := true;
      end Signal;
   end Event;

   task EventDispatcherTask is
      pragma Priority (System.Priority'Last - 5);
   end EventDispatcherTask;
   task body EventDispatcherTask is
      Next_Release : Time := Clock;
      Period       : constant Time_Span := Milliseconds (10);
      UpState      : Boolean := False;
      DownState    : Boolean := False;
      LeftState    : Boolean := False;
      RightState   : Boolean := False;
      OnLine       : Boolean := False;
      Light        : Integer;
   begin
      loop
         if button_pressed (UpButton) /= UpState then
            UpState := not UpState;
            if UpState then
               Event.Signal (UpPressed);
            else
               Event.Signal (UpReleased);
            end if;
         end if;

         if button_pressed (DownButton) /= DownState then
            DownState := not DownState;
            if DownState then
               Event.Signal (DownPressed);
            else
               Event.Signal (DownReleased);
            end if;
         end if;

         if button_pressed (LeftButton) /= LeftState then
            LeftState := not LeftState;
            if LeftState then
               Event.Signal (LeftPressed);
            else
               Event.Signal (LeftReleased);
            end if;
         end if;

         if button_pressed (RightButton) /= RightState then
            RightState := not RightState;
            if RightState then
               Event.Signal (RightPressed);
            else
               Event.Signal (RightReleased);
            end if;
         end if;

         Light := read_light_sensor (LS2);
         if Light /= 0 and then (Light < Line_Threshold) /= OnLine then
            OnLine := not OnLine;
            if OnLine then
               Event.Signal (LineDetected);
            else
               Event.Signal (LineLost);
            end if;
         end if;

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end EventDispatcherTask;

   task MotorControlTask is
      pragma Priority (System.Priority'Last - 4);
   end MotorControlTask;

   task body MotorControlTask is
      Received              : EventID;
      Base                  : constant MotorSpeed :=
        500;   -- straight driving speed
      Spin                  : constant MotorSpeed :=
        300;   -- turning-in-place speed
      Up, Down, Left, Right : Boolean := False;
      On_Line               : Boolean := False;
      Blocked               : Direction := None;
      Last_Move             : Direction := None;
      Drive                 : Direction;
      L, R                  : MotorSpeed;

      Next_Release : Time := Clock;
      Period       : constant Time_Span := Milliseconds (5);
   begin
      loop
         if read_distance_sensor < 200 then
            L := read_light_sensor (LS1);
            R := read_light_sensor (LS3);
         else
            L := 0;
            R := 0;
         end if;

         set_motor_speed (LeftMotor, L);
         set_motor_speed (RightMotor, R);

         Put_Line
           (EventID'Image (Received)
            & "  on_line="
            & Boolean'Image (On_Line)
            & "  blocked="
            & Direction'Image (Blocked)
            & "  L="
            & Integer'Image (L)
            & "  R="
            & Integer'Image (R));

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end MotorControlTask;

   procedure Background is
   begin
      while not simulation_stopped loop
         delay 0.25;
      end loop;
   end Background;

end Tasks;
