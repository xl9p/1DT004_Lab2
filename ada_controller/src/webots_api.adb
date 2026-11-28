with Ada.Exceptions;
with Ada.Streams;  use Ada.Streams;
with GNAT.Sockets; use GNAT.Sockets;
with Interfaces;   use Interfaces;
with Ada.Text_IO;  use Ada.Text_IO;
with Ada.Unchecked_Conversion;
with System;

package body Webots_API is
   Webots_API_Exception : exception;

   --  Rx and Tx packet specifications
   --  Includes their representation clauses to specify how they should be stored.
   type Tx_Package is record
      left_motor_speed  : Integer_16;
      right_motor_speed : Integer_16;
   end record;

   type Sim_Status_Byte is record
      simulation_stopped   : Boolean;
      up_button_pressed    : Boolean;
      down_button_pressed  : Boolean;
      left_button_pressed  : Boolean;
      right_button_pressed : Boolean;
   end record;
   for Sim_Status_Byte use
     record
       simulation_stopped   at 0 range 0 .. 0;
       up_button_pressed    at 0 range 1 .. 1;
       down_button_pressed  at 0 range 2 .. 2;
       left_button_pressed  at 0 range 3 .. 3;
       right_button_pressed at 0 range 4 .. 4;
     end record;
   for Sim_Status_Byte'Size use 8;
   procedure Read_Status
     (Stream : not null access Root_Stream_Type'Class;
      Item   : out Sim_Status_Byte);
   for Sim_Status_Byte'Read use Read_Status;

   --  If the representation clauses are not included Ada adds 3 bytes padding.
   type Data_Field is array (1 .. 11) of Integer_32;
   for Data_Field'Component_Size use 32;
   for Data_Field'Size use 352;
   type Rx_Package is record
      simulation_time   : Unsigned_32;
      simulation_status : Sim_Status_Byte;
      data              : Data_Field;
   end record;
   for Rx_Package use
     record
       simulation_time   at 0 range 0 .. 31;
       simulation_status at 4 range 0 .. 7;
       data              at 5 range 0 .. 351;
     end record;
   for Rx_Package'Size use 392;

   --  'Read on Rx_Package will call 'Read for all members.
   --  Ada won't respect representation clause for Sim_Status_Byte record and will instead expect 5 bytes for each boolean.
   --  This will make 'Read call via the network stream wait for 53 bytes, while the sim only sends 49, thus blocking it.
   --  Therefore overwrite the 'Read method.
   function To_Status is new
     Ada.Unchecked_Conversion (Unsigned_8, Sim_Status_Byte);
   procedure Read_Status
     (Stream : not null access Root_Stream_Type'Class;
      Item   : out Sim_Status_Byte)
   is
      Raw : Unsigned_8;
   begin
      Unsigned_8'Read (Stream, Raw);
      Item := To_Status (Raw);
   end Read_Status;

   protected Obj is
      procedure set_motor_speed (id : MotorID; value : Integer);
      function get_light_sensor (id : LightSensorID) return Integer;
      function get_distance_sensor (id : DistanceSensorID) return Integer;
      function get_simulation_stopped return Boolean;
      function get_button_pressed (id : ButtonID) return Boolean;
      function get_simulation_time return Integer;

      function get_sent_package return Tx_Package;
      procedure set_recv_package (p : Rx_Package);
   private
      sent_package : Tx_Package := (0, 0);
      recv_package : Rx_Package;
   end Obj;

   protected body Obj is
      procedure set_motor_speed (id : MotorID; value : Integer) is
      begin
         case id is
            when LeftMotor  =>
               sent_package.left_motor_speed := Integer_16 (value);

            when RightMotor =>
               sent_package.right_motor_speed := Integer_16 (value);

            when others     =>
               Ada.Exceptions.Raise_Exception
                 (E       => Webots_API_Exception'Identity,
                  Message => "Not a valid MotorID.");
         end case;
      end set_motor_speed;

      function get_light_sensor (id : LightSensorID) return Integer is
      begin
         case id is
            when LS1    =>
               return Integer (recv_package.data (1));

            when LS2    =>
               return Integer (recv_package.data (2));

            when LS3    =>
               return Integer (recv_package.data (3));

            when others =>
               Ada.Exceptions.Raise_Exception
                 (E       => Webots_API_Exception'Identity,
                  Message => "Not a valid LightSensorID.");
         end case;
      end get_light_sensor;

      function get_distance_sensor (id : DistanceSensorID) return Integer is
      begin
         case id is
            when DS_RIGHT_00   =>
               return Integer (recv_package.data (4));

            when DS_RIGHT_45   =>
               return Integer (recv_package.data (5));

            when DS_RIGHT_90   =>
               return Integer (recv_package.data (6));

            when DS_RIGHT_REAR =>
               return Integer (recv_package.data (7));

            when DS_LEFT_REAR  =>
               return Integer (recv_package.data (8));

            when DS_LEFT_90    =>
               return Integer (recv_package.data (9));

            when DS_LEFT_45    =>
               return Integer (recv_package.data (10));

            when DS_LEFT_00    =>
               return Integer (recv_package.data (11));

            when others        =>
               Ada.Exceptions.Raise_Exception
                 (E       => Webots_API_Exception'Identity,
                  Message => "Not a valid DistanceSensorID.");
         end case;
      end get_distance_sensor;

      function get_simulation_stopped return Boolean is
      begin
         return recv_package.simulation_status.simulation_stopped;
      end get_simulation_stopped;

      function get_button_pressed (id : ButtonID) return Boolean is
      begin
         case id is
            when UpButton    =>
               return recv_package.simulation_status.up_button_pressed;

            when DownButton  =>
               return recv_package.simulation_status.down_button_pressed;

            when LeftButton  =>
               return recv_package.simulation_status.left_button_pressed;

            when RightButton =>
               return recv_package.simulation_status.right_button_pressed;

            when others      =>
               Ada.Exceptions.Raise_Exception
                 (E       => Webots_API_Exception'Identity,
                  Message => "Not a valid ButtonID.");
         end case;
      end get_button_pressed;

      function get_simulation_time return Integer is
      begin
         return Integer (recv_package.simulation_time);
      end get_simulation_time;

      procedure set_recv_package (p : Rx_Package) is
      begin
         recv_package := p;
      end set_recv_package;

      function get_sent_package return Tx_Package is
      begin
         return sent_package;
      end get_sent_package;

   end Obj;

   task body WebotsSync is
      Client    : Socket_Type;
      Address   : Sock_Addr_Type;
      Channel   : Stream_Access;
      tx_buffer : Tx_Package;
      rx_buffer : Rx_Package;
   begin
      accept start do
         GNAT.Sockets.Initialize;
         Create_Socket (Client);
         Address.Addr := Inet_Addr ("127.0.0.1");
         Address.Port := 10020;

         Connect_Socket (Client, Address);
         Channel := Stream (Client);
      end start;
      loop
         accept sync do
            -- update sent_package before sync as needed
            tx_buffer := Obj.get_sent_package;
            --  Put_Line ("Sending" & Integer'Image (tx_buffer'Size / 8) & " bytes.");
            Tx_Package'Write (Channel, tx_buffer);

            --  Put_Line ("Expecting bytes:" & Integer'Image (Rx_Package'Size / 8));
            Rx_Package'Read (Channel, rx_buffer);
            --  Put_Line ("Received" & Integer'Image (rx_buffer'Size / 8) & " bytes.");
            Obj.set_recv_package (rx_buffer);
         end sync;
         if simulation_stopped then
            Close_Socket (Client);
            exit;
         end if;
      end loop;
   end WebotsSync;

   procedure set_motor_speed (id : MotorID; value : MotorSpeed) is
   begin
      Obj.set_motor_speed (id, value);
   end set_motor_speed;

   function read_light_sensor (id : LightSensorID) return Integer is
   begin
      return Obj.get_light_sensor (id);
   end read_light_sensor;

   function read_distance_sensor (id : DistanceSensorID) return Integer is
   begin
      return Obj.get_distance_sensor (id);
   end read_distance_sensor;

   -- returns true if simulation is reset or reloaded in Webots (not paused)
   function simulation_stopped return Boolean is
   begin
      return Obj.get_simulation_stopped;
   end simulation_stopped;

   function button_pressed (id : ButtonID) return Boolean is
   begin
      return Obj.get_button_pressed (id);
   end button_pressed;

   function simulation_time return Integer is
   begin
      return Obj.get_simulation_time;
   end simulation_time;

begin
   null;
end Webots_API;
