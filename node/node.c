/*
 * node.c — a C stand-in for a battery humidity sensor in a museum store room.
 *
 * There is no hardware in this sample. This program plays the sensor. Every
 * report carries the interval it promises until the next one:
 *   - battery fine: a report every 500 ms;
 *   - "lowbat": the sensor saves power and reports every 3000 ms, saying so;
 *   - "fail": the sensor stops reporting altogether;
 *   - "badfw": faulty firmware promises a report only every 3600 s.
 * Humidity holds near 48 % with a fixed wobble.
 *
 *   out: {"seq":7,"rh":48.2,"battery":"ok","every_ms":500}
 *
 * Build: cc -O2 -o node node.c
 */
#include <stdio.h>
#include <string.h>
#include <sys/select.h>
#include <sys/time.h>

static long long now_ms(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (long long)tv.tv_sec * 1000 + tv.tv_usec / 1000;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    /* Unbuffered: a second command already sent must stay visible to select(). */
    setvbuf(stdin, NULL, _IONBF, 0);
    static const double wobble[] = { 48.0, 48.2, 47.9, 48.1, 48.3, 47.8 };
    int seq = 0, low = 0, dead = 0;
    long long every = 500, last = 0;
    char line[32];
    for (;;) {
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(0, &fds);
        struct timeval tv = { 0, 50000 };
        if (select(1, &fds, NULL, NULL, &tv) > 0) {
            if (!fgets(line, sizeof line, stdin)) return 0;
            /* A slower interval is announced in a report before the sensor slows down. */
            if (strncmp(line, "lowbat", 6) == 0) { low = 1; every = 3000; last = 0; }
            else if (strncmp(line, "fail", 4) == 0) dead = 1;
            else if (strncmp(line, "badfw", 5) == 0) { every = 3600000; last = 0; }
        }
        if (!dead && now_ms() - last >= every) {
            last = now_ms();
            printf("{\"seq\":%d,\"rh\":%.1f,\"battery\":\"%s\",\"every_ms\":%lld}\n",
                   seq + 1, wobble[seq % 6], low ? "low" : "ok", every);
            seq++;
        }
    }
}
