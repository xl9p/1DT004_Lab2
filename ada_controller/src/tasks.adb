with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Bounded;
with System;

with Webots_API; use Webots_API;

package body Tasks is
   -------------
   --  Tasks  --
   -------------

   --- LOGGING
   Buffer_Capacity : constant := 256;
   Msg_Max_Length  : constant := 64;
   package Msg_Strings is new
     Ada.Strings.Bounded.Generic_Bounded_Length (Max => Msg_Max_Length);
   use Msg_Strings;
   type Buffer_Index is mod Buffer_Capacity;
   type Msg_Array is array (Buffer_Index) of Bounded_String;
   protected MsgBuffer is
      pragma Priority (System.Priority'Last - 2);

      procedure Push (X : Bounded_String);
      entry Pop (X : out Bounded_String);
   private
      Msgs         : Msg_Array;
      Head         : Buffer_Index := 0;
      Tail         : Buffer_Index := 0;
      Num_Elements : Natural := 0;
   end MsgBuffer;
   protected body MsgBuffer is
      procedure Push (X : in Bounded_String) is
      begin
         if Num_Elements < Msgs'Length then
            Msgs (Head) := X;
            Head := Head + 1;
            Num_Elements := Num_Elements + 1;
         end if;
      end Push;

      entry Pop (X : out Bounded_String) when Num_Elements > 0 is
      begin
         X := Msgs (Tail);
         Tail := Tail + 1;
         Num_Elements := Num_Elements - 1;
      end Pop;
   end MsgBuffer;

   procedure Log (Msg : in String) is
   begin
      MsgBuffer.Push
        (To_Bounded_String
           (("Time:"
             & Duration'Image (To_Duration (Clock - Start_Time))
             & " "
             & Msg),
            Drop => Ada.Strings.Right));
   end Log;

   task DisplayTask is
      pragma Priority (System.Priority'Last - 5);
   end DisplayTask;
   task body DisplayTask is
      Msg          : Bounded_String;
      Next_Release : Time := Clock;
      Period       : constant Time_Span := Milliseconds (10);
   begin
      loop
         MsgBuffer.Pop (Msg);
         Put_Line (To_String (Msg));

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end DisplayTask;
   --- LOGGING end

   --- Robot control
   protected MotorsState is
      pragma Priority (System.Priority'Last - 2);

      procedure SetSpeed (Motor : MotorID; Speed : MotorSpeed);
      function GetSpeed (Motor : MotorID) return MotorSpeed;
      procedure ApplyBreak;
      procedure RemoveBreak;
   private
      LMotor_Speed : MotorSpeed := 0;
      RMotor_Speed : MotorSpeed := 0;
      Is_Breaking  : Boolean := False;
   end MotorsState;
   protected body MotorsState is
      procedure SetSpeed (Motor : MotorID; Speed : MotorSpeed) is
      begin
         if Is_Breaking = False then
            case Motor is
               when LeftMotor  =>
                  LMotor_Speed := Speed;

               when RightMotor =>
                  RMotor_Speed := Speed;
            end case;
         end if;
      end SetSpeed;

      function GetSpeed (Motor : MotorID) return MotorSpeed is
      begin
         case Motor is
            when LeftMotor  =>
               return LMotor_Speed;

            when RightMotor =>
               return RMotor_Speed;
         end case;
      end GetSpeed;

      procedure ApplyBreak is
      begin
         Is_Breaking := True;
         LMotor_Speed := 0;
         RMotor_Speed := 0;
      end ApplyBreak;

      procedure RemoveBreak is
      begin
         Is_Breaking := False;
      end RemoveBreak;
   end MotorsState;

   task LineFollowingTask is
      pragma Priority (System.Priority'Last - 3);
   end LineFollowingTask;
   task body LineFollowingTask is
      LGS_Value        : Integer := 900;
      MGS_Value        : Integer := 900;
      RGS_Value        : Integer := 900;
      Tgt_LMotor_Speed : MotorSpeed := 0;
      Tgt_RMotor_Speed : MotorSpeed := 0;
      Next_Release     : Time := Clock;
      Period           : constant Time_Span := Milliseconds (6);
   begin
      loop
         LGS_Value := read_light_sensor (LS1);
         RGS_Value := read_light_sensor (LS3);

         Tgt_LMotor_Speed := LGS_Value;
         Tgt_RMotor_Speed := RGS_Value;

         MotorsState.SetSpeed (LeftMotor, Tgt_LMotor_Speed);
         MotorsState.SetSpeed (RightMotor, Tgt_RMotor_Speed);

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end LineFollowingTask;

   task DistanceTask is
      pragma Priority (System.Priority'Last - 2);
   end DistanceTask;
   task body DistanceTask is
      Obstacle_Threshold : constant Integer := 100;
      DS_Value           : Integer := 0;
      Obstacle_Detected  : Boolean := False;
      Should_Break       : Boolean := False;
      Next_Release       : Time := Clock;
      Period             : constant Time_Span := Milliseconds (5);
   begin
      loop
         DS_Value := read_distance_sensor;
         Should_Break := DS_Value >= Obstacle_Threshold;

         if Should_Break /= Obstacle_Detected then
            Obstacle_Detected := Should_Break;

            if Obstacle_Detected then
               MotorsState.ApplyBreak;
               Put_Line ("Obstacle detected, applying break!");
            else
               MotorsState.RemoveBreak;
               Put_Line ("No obstacle detected, removing break!");
            end if;
         end if;

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end DistanceTask;

   task MotorControlTask is
      pragma Priority (System.Priority'Last - 4);
   end MotorControlTask;
   task body MotorControlTask is
      LMotor_Speed : MotorSpeed := 0;
      RMotor_Speed : MotorSpeed := 0;
      Next_Release : Time := Clock;
      Period       : constant Time_Span := Milliseconds (4);
   begin
      loop
         LMotor_Speed := MotorsState.GetSpeed (LeftMotor);
         RMotor_Speed := MotorsState.GetSpeed (RightMotor);

         set_motor_speed (LeftMotor, LMotor_Speed);
         set_motor_speed (RightMotor, RMotor_Speed);

         Log
           ("LMotor:"
            & MotorSpeed'Image (LMotor_Speed)
            & "; RMotor:"
            & MotorSpeed'Image (RMotor_Speed));

         Next_Release := Next_Release + Period;
         delay until Next_Release;

         exit when simulation_stopped;
      end loop;
   end MotorControlTask;
   --- Robot control end

   procedure Background is
   begin
      while not simulation_stopped loop
         delay 0.25;
      end loop;
   end Background;

end Tasks;
