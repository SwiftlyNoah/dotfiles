// fan-control: the Mac Studio's fans, automatic or at a set speed for a while.
//
//   fan-control read                    the fans as JSON (any account)
//   fan-control daemon REQUEST STATE    run as root by launchd (configuration.nix)
//
// The daemon reads REQUEST every 2 seconds, a file only its owner can write (home/bin/fan-speed
// writes it), holding one line: "auto", or "manual PERCENT UNTIL" (PERCENT of the fans' top
// speed, 0 to 100; UNTIL in epoch seconds, at most a day ahead, or 0 for until changed). It sets
// both fans to match through the SMC, and writes STATE as JSON for the bar.
//
// It never sets a fan below the SMC's own minimum, and it hands the fans back to macOS (auto)
// when a manual speed runs out, when the request can't be read or makes no sense, when the CPU
// passes HOT_C, when the temperature reading is older than a minute (the sensor log,
// apps/studio-sensors), and when it stops.
#include <IOKit/IOKitLib.h>
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define HOT_C 90.0
#define TEMPS "/Users/Shared/studio-sensors/latest.json"
#define MAX_AHEAD (24 * 3600)

typedef struct { uint32_t dataSize; uint32_t dataType; uint8_t dataAttributes; } KeyInfo;
typedef struct {
  uint32_t key;
  struct { uint8_t major, minor, build, reserved; uint16_t release; } vers;
  struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } pLimitData;
  KeyInfo keyInfo;
  uint8_t result, status, data8;
  uint32_t data32;
  uint8_t bytes[32];
} SMCParam;

enum { READ_BYTES = 5, WRITE_BYTES = 6, KEY_INFO = 9 };
static io_connect_t conn;

static uint32_t key4(const char *s) {
  return ((uint32_t)s[0] << 24) | ((uint32_t)s[1] << 16) | ((uint32_t)s[2] << 8) | (uint32_t)s[3];
}

static int smc(SMCParam *in, SMCParam *out) {
  size_t size = sizeof(SMCParam);
  memset(out, 0, sizeof *out);
  return IOConnectCallStructMethod(conn, 2, in, sizeof(SMCParam), out, &size) != kIOReturnSuccess || out->result;
}

static int info(const char *key, KeyInfo *ki) {
  SMCParam in = {0}, out;
  in.key = key4(key);
  in.data8 = KEY_INFO;
  if (smc(&in, &out)) return -1;
  *ki = out.keyInfo;
  return 0;
}

static int read_key(const char *key, uint8_t *bytes, uint32_t *size) {
  KeyInfo ki;
  if (info(key, &ki)) return -1;
  SMCParam in = {0}, out;
  in.key = key4(key);
  in.keyInfo.dataSize = ki.dataSize;
  in.data8 = READ_BYTES;
  if (smc(&in, &out)) return -1;
  memcpy(bytes, out.bytes, ki.dataSize);
  *size = ki.dataSize;
  return 0;
}

static int write_key(const char *key, const uint8_t *bytes, uint32_t size) {
  KeyInfo ki;
  if (info(key, &ki) || ki.dataSize != size) return -1;
  SMCParam in = {0}, out;
  in.key = key4(key);
  in.keyInfo.dataSize = size;
  in.data8 = WRITE_BYTES;
  memcpy(in.bytes, bytes, size);
  return smc(&in, &out);
}

static float read_float(const char *key) {
  uint8_t b[32];
  uint32_t n;
  float f = -1;
  if (read_key(key, b, &n) == 0 && n == 4) memcpy(&f, b, 4);
  return f;
}

static int fan_count(void) {
  uint8_t b[32];
  uint32_t n;
  if (read_key("FNum", b, &n) || n != 1) return 0;
  return b[0] > 8 ? 8 : b[0];
}

static void fan_key(char *out, int fan, const char *suffix) { snprintf(out, 5, "F%d%s", fan, suffix); }

static int fan_mode(int fan) {
  char k[5];
  uint8_t b[32];
  uint32_t n;
  fan_key(k, fan, "md");
  return read_key(k, b, &n) == 0 && n == 1 ? b[0] : -1;
}

/// Auto: macOS's own fan curve.
static void set_auto(void) {
  for (int i = 0; i < fan_count(); i++) {
    char k[5];
    uint8_t zero = 0;
    fan_key(k, i, "md");
    if (fan_mode(i) != 0) write_key(k, &zero, 1);
  }
}

/// Manual: every fan at PERCENT of its top speed, never below its minimum.
static int set_manual(int percent) {
  int failed = 0;
  for (int i = 0; i < fan_count(); i++) {
    char k[5];
    fan_key(k, i, "Mn");
    float mn = read_float(k);
    fan_key(k, i, "Mx");
    float mx = read_float(k);
    if (mn <= 0 || mx <= mn) { failed = 1; continue; }
    float target = mx * percent / 100.0f;
    if (target < mn) target = mn;
    if (target > mx) target = mx;
    uint8_t one = 1;
    fan_key(k, i, "md");
    if (fan_mode(i) != 1 && write_key(k, &one, 1)) failed = 1;
    fan_key(k, i, "Tg");
    if (write_key(k, (uint8_t *)&target, 4)) failed = 1;
  }
  return failed ? -1 : 0;
}

static void print_fans(FILE *f, const char *mode, int percent, long until, const char *why) {
  fprintf(f, "{\"t\":%ld,\"mode\":\"%s\",\"percent\":%d,\"until\":%ld,\"why\":\"%s\",\"fans\":[",
          (long)time(NULL), mode, percent, until, why);
  int n = fan_count();
  for (int i = 0; i < n; i++) {
    char k[5];
    fan_key(k, i, "Ac");
    float ac = read_float(k);
    fan_key(k, i, "Mn");
    float mn = read_float(k);
    fan_key(k, i, "Mx");
    float mx = read_float(k);
    fan_key(k, i, "Tg");
    float tg = read_float(k);
    fprintf(f, "%s{\"rpm\":%.0f,\"min\":%.0f,\"max\":%.0f,\"target\":%.0f,\"manual\":%s,\"percent\":%.0f}",
            i ? "," : "", ac, mn, mx, tg, fan_mode(i) == 1 ? "true" : "false", mx > 0 ? ac * 100 / mx : 0);
  }
  fprintf(f, "]}\n");
}

/// The CPU's temperature from the sensor log, or -1 if it's missing or older than a minute.
static double cpu_temp(void) {
  struct stat st;
  if (stat(TEMPS, &st) || time(NULL) - st.st_mtime > 60) return -1;
  FILE *f = fopen(TEMPS, "r");
  if (!f) return -1;
  char buf[4096];
  size_t n = fread(buf, 1, sizeof buf - 1, f);
  fclose(f);
  buf[n] = 0;
  char *p = strstr(buf, "\"temp_c\":{\"cpu\":");
  return p ? atof(p + strlen("\"temp_c\":{\"cpu\":")) : -1;
}

static volatile sig_atomic_t stopping = 0;
static void on_signal(int sig) { (void)sig; stopping = 1; }

static void write_state(const char *path, const char *mode, int percent, long until, const char *why) {
  char tmp[1024];
  snprintf(tmp, sizeof tmp, "%s.tmp", path);
  FILE *f = fopen(tmp, "w");
  if (!f) return;
  print_fans(f, mode, percent, until, why);
  fclose(f);
  chmod(tmp, 0644);
  rename(tmp, path);
}

static int daemon_loop(const char *request, const char *state) {
  signal(SIGTERM, on_signal);
  signal(SIGINT, on_signal);
  while (!stopping) {
    const char *why = "";
    int percent = -1;
    long until = 0;
    FILE *f = fopen(request, "r");
    char line[128] = "";
    if (f) {
      if (!fgets(line, sizeof line, f)) line[0] = 0;
      fclose(f);
    }
    long now = (long)time(NULL);
    if (strncmp(line, "manual ", 7) == 0) {
      char *end;
      long p = strtol(line + 7, &end, 10);
      long u = strtol(end, &end, 10);
      if (p < 0 || p > 100) why = "the request's speed isn't 0 to 100";
      else if (u != 0 && (u < now || u > now + MAX_AHEAD)) why = u < now ? "the set speed ran out" : "the request runs too far ahead";
      else { percent = (int)p; until = u; }
    }
    if (percent >= 0) {
      double t = cpu_temp();
      if (t < 0) { percent = -1; why = "no fresh CPU temperature"; }
      else if (t >= HOT_C) { percent = -1; why = "the CPU is hot, so macOS has the fans"; }
    }
    if (percent >= 0 && set_manual(percent) == 0) {
      write_state(state, "manual", percent, until, "");
    } else {
      if (percent >= 0) why = "the SMC refused the speed";
      set_auto();
      write_state(state, "auto", -1, 0, why);
    }
    sleep(2);
  }
  set_auto();
  write_state(state, "auto", -1, 0, "fan-control stopped");
  return 0;
}

int main(int argc, char **argv) {
  io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
  if (!service || IOServiceOpen(service, mach_task_self(), 0, &conn) != kIOReturnSuccess) {
    fprintf(stderr, "fan-control: can't open the SMC\n");
    return 1;
  }
  if (argc == 2 && strcmp(argv[1], "read") == 0) {
    print_fans(stdout, fan_mode(0) == 1 ? "manual" : "auto", -1, 0, "");
    return 0;
  }
  if (argc == 4 && strcmp(argv[1], "daemon") == 0) {
    if (geteuid() != 0) {
      fprintf(stderr, "fan-control: the daemon needs root to write to the SMC\n");
      return 1;
    }
    return daemon_loop(argv[2], argv[3]);
  }
  fprintf(stderr, "usage: fan-control read | fan-control daemon REQUEST STATE\n");
  return 2;
}
