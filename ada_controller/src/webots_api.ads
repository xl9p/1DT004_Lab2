package Webots_API is

   task WebotsSync is
      entry start; -- initialisation of the sync task
      entry sync;  -- syncs data with Webots
   end WebotsSync;

   type MotorID is (LeftMotor, RightMotor);
   type LightSensorID is (LS1, LS2, LS3); -- ground facing light sensors
   type DistanceSensorID is
     (DS_RIGHT_00,
      DS_RIGHT_45,
      DS_RIGHT_90,
      DS_RIGHT_REAR,
      DS_LEFT_REAR,
      DS_LEFT_90,
      DS_LEFT_45,
      DS_LEFT_00); -- distance sensors
   type ButtonID is (UpButton, DownButton, LeftButton, RightButton);
   subtype MotorSpeed is Integer range -999 .. 999;
   procedure set_motor_speed (id : MotorID; value : MotorSpeed);
   function read_light_sensor (id : LightSensorID) return Integer;
   function read_distance_sensor (id : DistanceSensorID) return Integer;
   function simulation_stopped return Boolean;
   function button_pressed (id : ButtonID) return Boolean;
   function simulation_time return Integer;

end Webots_API;
