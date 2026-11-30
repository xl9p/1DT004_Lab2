with Ada.Text_IO;   use Ada.Text_IO;
with Ada.Real_Time; use Ada.Real_Time;
with System;

with Webots_API; use Webots_API;

package body Tasks is
   -------------
   --  Tasks  --
   -------------
   type EventID is
     (UpPressed, DownPressed, LeftPressed, RightPressed,
      UpReleased, DownReleased, LeftReleased, RightReleased,
      LineDetected,
      LineLost,
      Stop);

   type Move is (Stopped, Forward, Backward, Spin_Left, Spin_Right);

   --  The move that exactly undoes a given move
   Opposite : constant array (Move) of Move :=
     (Stopped => Stopped, Forward => Backward, Backward => Forward,
      Spin_Left => Spin_Right, Spin_Right => Spin_Left);

   protected Event is
      entry Wait (id : out EventID);
      entry Signal (id : in EventID);
   private
      pragma Priority (System.Priority'Last);
      current_id : EventID;
      signalled  : Boolean := false;
   end Event;
   protected body Event is
      entry Wait (id : out EventID) when Signalled is
      begin
         id := current_id;
         signalled := false;
      end Wait;

      entry Signal (id : in EventID) when not signalled is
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
      --  Events to send when each button goes down / up
      Pressed      : constant array (ButtonID) of EventID :=
        (UpPressed, DownPressed, LeftPressed, RightPressed);
      Released     : constant array (ButtonID) of EventID :=
        (UpReleased, DownReleased, LeftReleased, RightReleased);
      Held         : array (ButtonID) of Boolean := (others => False);
      OnLine       : Boolean := False;
      Light        : Integer;
   begin
      loop

         for B in ButtonID loop
            if button_pressed (B) /= Held (B) then
               Held (B) := not Held (B);
               if Held (B) then
                  Event.Signal (Pressed (B));
               else
                  Event.Signal (Released (B));
               end if;
            end if;
         end loop;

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

      Event.Signal (Stop);
   end EventDispatcherTask;

   task MotorControlTask is
      pragma Priority (System.Priority'Last - 4);
   end MotorControlTask;

   task body MotorControlTask is
      Received  : EventID;
      Base      : constant MotorSpeed := 500;
      Spin      : constant MotorSpeed := 300;
      Up, Down, Left, Right : Boolean := False;
      On_Line   : Boolean := False;
      Escape    : Move := Stopped;
      Last_Move : Move := Stopped;
      Wanted    : Move;
      L, R      : MotorSpeed;
   begin
      loop
         Event.Wait (Received);

         case Received is
            when UpPressed     => Up    := True;
            when UpReleased    => Up    := False;
            when DownPressed   => Down  := True;
            when DownReleased  => Down  := False;
            when LeftPressed   => Left  := True;
            when LeftReleased  => Left  := False;
            when RightPressed  => Right := True;
            when RightReleased => Right := False;
            when LineDetected  =>
               On_Line := True;
               Escape  := Opposite (Last_Move);
            when LineLost      => On_Line := False;
            when Stop          => exit;
         end case;

         if Up and not Down then
            Wanted := Forward;
         elsif Down and not Up then
            Wanted := Backward;
         elsif Left and not Right then
            Wanted := Spin_Left;
         elsif Right and not Left then
            Wanted := Spin_Right;
         else
            Wanted := Stopped;
         end if;

         if On_Line and Escape /= Stopped and Wanted /= Escape then
            Wanted := Stopped;
         end if;

         case Wanted is
            when Stopped    => L := 0;      R := 0;
            when Forward    => L := Base;   R := Base;
            when Backward   => L := -Base;  R := -Base;
            when Spin_Left  => L := -Spin;  R := Spin;
            when Spin_Right => L := Spin;   R := -Spin;
         end case;

         --  Curve by slowing one wheel (not on the line: back out straight)
         if (Wanted = Forward or Wanted = Backward)
           and not On_Line and Left /= Right
         then
            if Left then L := L / 2; else R := R / 2; end if;
         end if;

         if Wanted /= Stopped then
            Last_Move := Wanted;
         end if;

         set_motor_speed (LeftMotor, L);
         set_motor_speed (RightMotor, R);

         Put_Line (EventID'Image (Received) &
                   "  on_line=" & Boolean'Image (On_Line) &
                   "  move=" & Move'Image (Wanted) &
                   "  L=" & Integer'Image (L) & "  R=" & Integer'Image (R));
      end loop;
   end MotorControlTask;

   procedure Background is
   begin
      while not simulation_stopped loop
         delay 0.25;
      end loop;
   end Background;

end Tasks;
