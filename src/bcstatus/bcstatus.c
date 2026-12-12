/* bcstatus - Battle Cat status light (pre-built 2026-12-11, not installed yet).
 * Red = GPIO 2, green = GPIO 9, both on when the pin is low; green wins when both are on.
 * Uses only the normal Linux pin interface (/sys/class/gpio), never /dev/mem.
 * Reads what the CatPlay launcher already writes (no new work for it) four times a second:
 *   bench file exists              -> red steady, same as now (bench mode)
 *   <C>/.resetting exists          -> red fast blink (safety restart)
 *   catplay was up, now gone       -> red fast blink (stopped / restarting)
 *   state Running                  -> green steady (CarPlay running)
 *   state WaitingForIPhone         -> green slow blink (Jeep connected, waiting for the iPhone)
 *   state WaitingForCar            -> red slow blink (ready, waiting for the Jeep)
 *   anything else                  -> red steady (starting up)
 * Usage: bcstatus [-c catplay_dir] [-b bench_file]   (defaults /tmp/cp and /tmp/bench_mode_active)
 * Current pattern is written to /tmp/bcstatus.now for checking. SIGTERM puts red back on, green off.
 */
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

enum { STARTING, WAIT_CAR, WAIT_PHONE, RUNNING, STUCK, BENCH };
static const char *names[] = { "red steady (starting)", "red slow blink (waiting for Jeep)",
    "green slow blink (waiting for iPhone)", "green steady (CarPlay running)",
    "red fast blink (stopped/restarting)", "red steady (bench mode)" };

static int red_fd = -1, green_dir_fd = -1;
static int cur_red = -1, cur_green = -1;
static volatile sig_atomic_t quit;

static void put(int fd, const char *s) { if (fd >= 0) { lseek(fd, 0, SEEK_SET); write(fd, s, strlen(s)); } }
static void wr(const char *path, const char *s) { int f = open(path, O_WRONLY); if (f >= 0) { write(f, s, strlen(s)); close(f); } }

static void set(int red, int green)
{
    if (red != cur_red) { put(red_fd, red ? "0" : "1"); cur_red = red; }
    /* "low"/"high" on direction sets output and level in one step: no glitch */
    if (green != cur_green) { put(green_dir_fd, green ? "low" : "high"); cur_green = green; }
}

static int exists(const char *p) { return access(p, F_OK) == 0; }

static int pid_alive(const char *pidfile)
{
    char b[16] = {0}; int f = open(pidfile, O_RDONLY);
    if (f < 0) return 0;
    read(f, b, sizeof b - 1); close(f);
    int pid = atoi(b);
    return pid > 0 && kill(pid, 0) == 0;
}

static void read_state(const char *file, char *out, size_t n)
{
    out[0] = 0; int f = open(file, O_RDONLY);
    if (f < 0) return;
    ssize_t r = read(f, out, n - 1); close(f);
    if (r < 0) r = 0;
    out[r] = 0; out[strcspn(out, "\r\n ")] = 0;
}

static void on_term(int s) { (void)s; quit = 1; }

int main(int argc, char **argv)
{
    const char *C = "/tmp/cp", *bench = "/tmp/bench_mode_active";
    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "-c")) C = argv[i + 1];
        else if (!strcmp(argv[i], "-b")) bench = argv[i + 1];
    }
    char pidf[256], resetf[256], statef[256];
    snprintf(pidf, sizeof pidf, "%s/catplay.pid", C);
    snprintf(resetf, sizeof resetf, "%s/.resetting", C);
    snprintf(statef, sizeof statef, "%s/.sw_state", C);

    if (!exists("/sys/class/gpio/gpio2")) wr("/sys/class/gpio/export", "2");
    if (!exists("/sys/class/gpio/gpio9")) wr("/sys/class/gpio/export", "9");
    wr("/sys/class/gpio/gpio2/direction", "out");   /* already out; keeps its level */
    red_fd = open("/sys/class/gpio/gpio2/value", O_WRONLY);
    green_dir_fd = open("/sys/class/gpio/gpio9/direction", O_WRONLY);
    if (red_fd < 0 || green_dir_fd < 0) { fprintf(stderr, "bcstatus: LED pins not available\n"); return 1; }

    signal(SIGTERM, on_term); signal(SIGINT, on_term); signal(SIGHUP, on_term);
    nice(10);

    int seen_up = 0, last = -1;
    unsigned tick = 0;   /* 250 ms ticks */
    char st[48];
    struct timespec q = { 0, 250000000 };
    while (!quit) {
        int mode;
        int up = pid_alive(pidf);
        if (up) seen_up = 1;
        read_state(statef, st, sizeof st);
        if (exists(bench)) mode = BENCH;
        else if (exists(resetf) || (seen_up && !up)) mode = STUCK;
        else if (!strcmp(st, "Running")) mode = RUNNING;
        else if (!strcmp(st, "WaitingForIPhone")) mode = WAIT_PHONE;
        else if (!strcmp(st, "WaitingForCar")) mode = WAIT_CAR;
        else mode = STARTING;

        if (mode != last) {
            FILE *f = fopen("/tmp/bcstatus.now", "w");
            if (f) { fprintf(f, "%s\n", names[mode]); fclose(f); }
            last = mode; tick = 0;
        }
        int slow = (tick / 4) % 2 == 0;   /* 1 s on, 1 s off */
        int fast = tick % 2 == 0;         /* 250 ms on, 250 ms off */
        switch (mode) {
        case STARTING:   set(1, 0); break;
        case WAIT_CAR:   set(slow, 0); break;
        case WAIT_PHONE: set(0, slow); break;
        case RUNNING:    set(0, 1); break;
        case STUCK:      set(fast, 0); break;
        case BENCH:      set(1, 0); break;   /* plain red, as the dongle looks today */
        }
        tick++;
        nanosleep(&q, NULL);
    }
    set(1, 0);   /* back to the normal start-up look: red on, green off */
    unlink("/tmp/bcstatus.now");
    return 0;
}
