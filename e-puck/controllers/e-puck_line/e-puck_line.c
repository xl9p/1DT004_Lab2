#include <math.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <time.h>
#include <stdint.h>

#include <assert.h>

#include <webots/distance_sensor.h>
#include <webots/led.h>
#include <webots/light_sensor.h>
#include <webots/motor.h>
#include <webots/robot.h>

#include <webots/keyboard.h>

#ifdef _WIN32
#include <winsock2.h>
#include <winsock.h>
#else
#include <arpa/inet.h>  /* definition of inet_ntoa */
#include <netdb.h>      /* definition of gethostbyname */
#include <netinet/in.h> /* definition of struct sockaddr_in */
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h> /* definition of close */
#endif

#define SOCKET_PORT 10020
#define NB_IR_SENSOR 8

// Global defines
#define TRUE 1
#define FALSE 0
#define NO_SIDE -1
#define LEFT 0
#define RIGHT 1
#define WHITE 0
#define BLACK 1
#define SIMULATION 0  // for wb_robot_get_mode() function
#define REALITY 2     // for wb_robot_get_mode() function
#define TIME_STEP 4  // [ms]

// 8 IR proximity sensors
#define NB_DIST_SENS 8
#define PS_RIGHT_00 0
#define PS_RIGHT_45 1
#define PS_RIGHT_90 2
#define PS_RIGHT_REAR 3
#define PS_LEFT_REAR 4
#define PS_LEFT_90 5
#define PS_LEFT_45 6
#define PS_LEFT_00 7
WbDeviceTag ps[NB_DIST_SENS];
int ps_value[NB_DIST_SENS] = {0, 0, 0, 0, 0, 0, 0, 0};
const int PS_OFFSET_SIMULATION[NB_DIST_SENS] = {300, 300, 300, 300, 300, 300, 300, 300};
const int PS_OFFSET_REALITY[NB_DIST_SENS] = {480, 170, 320, 500, 600, 680, 210, 640};

// 3 IR ground color sensors
#define NB_GROUND_SENS 3
#define GS_WHITE 900
#define GS_LEFT 0
#define GS_CENTER 1
#define GS_RIGHT 2
WbDeviceTag gs[NB_GROUND_SENS];
unsigned short gs_value[NB_GROUND_SENS] = {0, 0, 0};

// Motors
WbDeviceTag left_motor, right_motor;

// LEDs
#define NB_LEDS 8
WbDeviceTag led[NB_LEDS];

/* Debugging */
#include <stdarg.h>
// comment out the following line to disable dprintf
#define DEBUG_PRINT
void debugPrintf(const char *format, ...){
  #ifdef DEBUG_PRINT
  va_list args;
  va_start(args, format);
  vprintf(format,args);
  va_end(args);
  #endif
}

/* TCP/IP Stuff */
static int fd;
static fd_set rfds;

static int accept_client(int server_fd) {
  int cfd;
  struct sockaddr_in client;
#ifndef _WIN32
  socklen_t asize;
#else
  int asize;
#endif
  struct hostent *client_info;

  asize = sizeof(struct sockaddr_in);

  cfd = accept(server_fd, (struct sockaddr *)&client, &asize);
  if (cfd == -1) {
    printf("cannot accept client\n");
    return -1;
  }
  client_info = gethostbyname((char *)inet_ntoa(client.sin_addr));
  printf("Accepted connection from: %s \n", client_info->h_name);

  return cfd;
}

static int create_socket_server(int port) {
  int sfd, rc;
  struct sockaddr_in address;

#ifdef _WIN32
  /* initialize the socket api */
  WSADATA info;

  rc = WSAStartup(MAKEWORD(1, 1), &info); /* Winsock 1.1 */
  if (rc != 0) {
    printf("cannot initialize Winsock\n");
    return -1;
  }
#endif
  /* create the socket */
  sfd = socket(AF_INET, SOCK_STREAM, 0);
  if (sfd == -1) {
    printf("cannot create socket\n");
    return -1;
  }

  /* fill in socket address */
  memset(&address, 0, sizeof(struct sockaddr_in));
  address.sin_family = AF_INET;
  address.sin_port = htons((unsigned short)port);
  address.sin_addr.s_addr = INADDR_ANY;

  /* bind to port */
  rc = bind(sfd, (struct sockaddr *)&address, sizeof(struct sockaddr));
  if (rc == -1) {
    printf("cannot bind port %d\n", port);
#ifdef _WIN32
    closesocket(sfd);
#else
    close(sfd);
#endif
    return -1;
  }

  /* listen for connections */
  if (listen(sfd, 1) == -1) {
    printf("cannot listen for connections\n");
#ifdef _WIN32
    closesocket(sfd);
#else
    close(sfd);
#endif
    return -1;
  }
  printf("Waiting for a connection on port %d...\n", port);

  return accept_client(sfd);
}

int recv_exact(int sock, void *buf, size_t len) {
  size_t total = 0;
  char *ptr = (char *)buf;
 
  while (total < len) {
    int n = recv(sock, ptr + total, (int)(len - total), 0);
    if (n <= 0) {
        return -1;
    }
    total += (size_t)n;
  }
  return 0;
}

#define STATUS_SIM_STOPPED  1u << 0 // Bit 0 (0x01)
#define STATUS_BTN_UP       1u << 1 // Bit 1 (0x02)
#define STATUS_BTN_DOWN     1u << 2 // Bit 2 (0x04)
#define STATUS_BTN_LEFT     1u << 3 // Bit 3 (0x08)
#define STATUS_BTN_RIGHT    1u << 4 // Bit 4 (0x10)

// Unalligned, should be fine unless we want to interact with addresses of unalligned members
#pragma pack(push, 1)
typedef struct tx_packet {
  uint32_t sim_time;
  uint8_t sim_status;
  int32_t data[11];
} tx_packet;
#pragma pack(pop)
static_assert(sizeof(tx_packet) == 49, "tx_packet must be 49 bytes");

#pragma pack(push, 1)
typedef struct rx_packet {
  int16_t left_motor_speed;
  int16_t right_motor_speed;
} rx_packet;
#pragma pack(pop)


void parse_recv_packet(const uint8_t *raw, rx_packet *out) {
    debugPrintf("Raw bytes: %02X %02X %02X %02X\n", raw[0], raw[1], raw[2], raw[3]);
    memcpy(out, raw, sizeof(*out));
}

void log_tx_packet(const tx_packet *packet) {
    debugPrintf(
        "Sim time: %u\n"
        "Sim status: 0x%02X [stop=%u up=%u down=%u left=%u right=%u]\n"
        "GS: %d %d %d; "
        "PS: %d %d %d %d %d %d %d %d\n",
        packet->sim_time,
        packet->sim_status,
        (packet->sim_status >> 0) & 1u,
        (packet->sim_status >> 1) & 1u,
        (packet->sim_status >> 2) & 1u,
        (packet->sim_status >> 3) & 1u,
        (packet->sim_status >> 4) & 1u,
        packet->data[0], packet->data[1], packet->data[2],
        packet->data[3], packet->data[4], packet->data[5], packet->data[6],
        packet->data[7], packet->data[8], packet->data[9], packet->data[10]
    );
}

void log_rx_packet(const rx_packet *packet) {
  debugPrintf("Speed values: left=%d right=%d\n", packet->left_motor_speed, packet->right_motor_speed);
}

//------------------------------------------------------------------------------
//
//    CONTROLLER
//
//------------------------------------------------------------------------------
////////////////////////////////////////////
// Simulation step function
void run(void){
  int ps_offset[NB_DIST_SENS] = {0};

  rx_packet from_ada = {};
  tx_packet to_ada = {};
  
  uint8_t rx_buf[4] = {0};

  // assuming right motor has same max velocity
  float motorMaxVelocity = wb_motor_get_max_velocity(left_motor);
  float newLeftSpeed, newRightSpeed;
  
  int status;

  to_ada.sim_time = 0u;
  while(1) {    
    if (recv_exact(fd, &rx_buf, sizeof(rx_buf)) == -1) { 
      debugPrintf("error reading from socket\n");
      return;
    }
    
    debugPrintf("Received:\n");
    parse_recv_packet(rx_buf, &from_ada);
    log_rx_packet(&from_ada);
 
    // read sensors, update motors and step the simulator
    // update motor commands
    float range = 1000.0;
    newLeftSpeed = ((float)from_ada.left_motor_speed)/range*motorMaxVelocity;
    newRightSpeed = ((float)from_ada.right_motor_speed)/range*motorMaxVelocity;

    wb_motor_set_velocity(left_motor, newLeftSpeed);
    wb_motor_set_velocity(right_motor, newRightSpeed);

    debugPrintf("New left motor speed: %f\n", newLeftSpeed);
    debugPrintf("New right motor speed: %f\n", newRightSpeed);

    // run the simulation
    status = wb_robot_step(TIME_STEP);

    // gs_value holds the three (optional) ground sensors in front of e-puck
    // we can pass 1 or more of these values to ada
    // in the lego lab, we only used 1 sensor
    for (int i = 0; i < NB_GROUND_SENS; ++i) {
      gs_value[i] = wb_distance_sensor_get_value(gs[i]);
      to_ada.data[i] = gs_value[i];
    }
    
    // read updated sensor values
    // this reads all distance sensors (8 of them)
    for (int i = 0; i < NB_DIST_SENS; ++i) {
      int ps_new_value = (int)wb_distance_sensor_get_value(ps[i]);
      ps_value[i] = ((ps_new_value - ps_offset[i]) < 0) ? 0 : (ps_new_value - ps_offset[i]);
      to_ada.data[3 + i] = ps_value[i];
    }
    
    // send simulation time in milliseconds
    to_ada.sim_time = (uint32_t)(wb_robot_get_time() * 1000u);
    to_ada.sim_status = (status == -1) ? STATUS_SIM_STOPPED : 0u;
    
    int cur_key = wb_keyboard_get_key();
    while(cur_key != -1) {
      switch(cur_key) {
        case WB_KEYBOARD_UP:
          to_ada.sim_status |= STATUS_BTN_UP;
          break;
        case WB_KEYBOARD_DOWN:
          to_ada.sim_status |= STATUS_BTN_DOWN;
          break;
        case WB_KEYBOARD_LEFT:
          to_ada.sim_status |= STATUS_BTN_LEFT;
          break;
        case WB_KEYBOARD_RIGHT:
          to_ada.sim_status |= STATUS_BTN_RIGHT;
          break;
        default:
          break; // other key presses are ignored;
      }
      cur_key = wb_keyboard_get_key();
    }
     
    debugPrintf("Sending:\n");
    log_tx_packet(&to_ada);
    
    send(fd, (const char *)&to_ada, sizeof(to_ada), 0);
    if(status == -1) { // simulation stopped or reset
      return;
    }
    debugPrintf("--\n\n");
  }
}

////////////////////////////////////////////
// Main
int main() {
  /* intialize Webots */
  wb_robot_init();

  /* initialization */
  char name[20];
  for (int i = 0; i < NB_LEDS; i++) {
    sprintf(name, "led%d", i);
    led[i] = wb_robot_get_device(name); /* get a handler to the sensor */
  }
  for (int i = 0; i < NB_DIST_SENS; i++) {
    sprintf(name, "ps%d", i);
    ps[i] = wb_robot_get_device(name); /* proximity sensors */
    wb_distance_sensor_enable(ps[i], TIME_STEP);
  }
  for (int i = 0; i < NB_GROUND_SENS; i++) {
    sprintf(name, "gs%d", i);
    gs[i] = wb_robot_get_device(name); /* ground sensors */
    wb_distance_sensor_enable(gs[i], TIME_STEP);
  }
  // motors
  left_motor = wb_robot_get_device("left wheel motor");
  right_motor = wb_robot_get_device("right wheel motor");
  wb_motor_set_position(left_motor, INFINITY);
  wb_motor_set_position(right_motor, INFINITY);
  wb_motor_set_velocity(left_motor, 0.0);
  wb_motor_set_velocity(right_motor, 0.0);

  wb_keyboard_enable(10); // read keyboud inputs every 10 ms

  printf("Robot has been initialized by Webots.\n");
  fd = create_socket_server(SOCKET_PORT);
  FD_ZERO(&rfds);
  FD_SET(fd, &rfds);

  run();
  
  wb_keyboard_disable();
  
  #ifdef _WIN32
    closesocket(fd);
  #else
    close(fd);
  #endif

  wb_robot_cleanup();
 
  return 0;
}
