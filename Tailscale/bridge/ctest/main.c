// The C calls as the app makes them, run by test.sh in a sandbox that lets nothing out of this Mac: starting makes a key, which has to come out through the save call and go
// back in at the next start. What the calls do on a tailnet is tsbridge's tests' business.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "ship_tailscale_save.h"
#include "libshiptailscale.h"

static char kept[65536];
static int count, saves, forgets, failures;

static int save(const void *bytes, int n) {
    if (!bytes || n == 0) { forgets++; count = 0; return 0; }
    if (n > (int)sizeof kept) return 1;
    memcpy(kept, bytes, n); count = n; saves++;
    return 0;
}
static int refuse(const void *bytes, int n) { (void)bytes; (void)n; return 1; }

static void check(const char *what, int ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); failures += !ok; }
static int says(const char *text) { char *s = ship_ts_status(); int found = strstr(s, text) != NULL; if (!found) printf("     %s\n", s); ship_ts_free(s); return found; }

static int started(char *e) { if (e) printf("     %s\n", e); int ok = e == NULL; ship_ts_free(e); return ok; }

int main(int argc, char **argv) {
    (void)argc;
    char *dir = argv[1]; int from = 0;
    check("not started: said, and a dial and a stop are harmless", says("\"Stopped\"") && ship_ts_dial(1, "100.64.0.1", 7455, 200, &from) == -1 && ship_ts_lane(3, "100.64.0.1", 7455, 5000, 200) == -1 && ship_ts_stop(1000) == 1);
    char *e = ship_ts_start(dir, "ship-iphone", "", NULL, 0, save);
    check("started with nothing", started(e));
    for (int i = 0; i < 100 && !saves; i++) usleep(50000);
    check("a key came out", saves > 0 && memmem(kept, count, "_machinekey", 11) != NULL);
    check("not signed in", says("\"haveKey\":false"));
    int code = ship_ts_dial(2, "100.64.0.1", 7455, 300, &from);
    check("a dial gives up", code < 0 && from == 0);
    check("a lane gives up", ship_ts_lane(4, "100.64.0.1", 7455, 5000, 300) < 0);
    ship_ts_cancel(4); ship_ts_cancel(2); ship_ts_cancel(99);      // over, or never made: nothing happens
    ship_ts_network_changed("en0");
    check("stopped", ship_ts_stop(5000) == 1);
    static char first[65536]; int firstCount = count; memcpy(first, kept, count);
    e = ship_ts_start(dir, "ship-iphone", "", first, firstCount, save);
    check("started with the key", started(e));
    usleep(500000);
    check("the same key", count == firstCount && memcmp(first, kept, count) == 0);
    e = ship_ts_logout(); ship_ts_free(e);
    check("signing out forgets it, with no network too", forgets > 0 && count == 0);
    check("stopped again", ship_ts_stop(5000) == 1);
    e = ship_ts_start(dir, "ship-iphone", "", NULL, 0, refuse);
    check("a key that cannot be kept is never used", e != NULL || says("\"haveKey\":false")); ship_ts_free(e);
    ship_ts_stop(5000);
    return failures != 0;
}
