// SillFeed.c's timeline, with no audio device: the IO cycles are made here.
#include SILL_FEED_SOURCE
#include <pthread.h>
#include <stdio.h>

static int checks, failed;
#define CHECK(ok, what) do { checks++; if (!(ok)) { failed++; printf("FAILED %s\n", what); } } while (0)

static float out[4096], in[60000];
static bool is(const float *p, uint32_t n, float from, float step) { for (uint32_t i = 0; i < n; i++) if (p[i] != from + step * i) return false; return true; }

static _Atomic bool done;
static void *writer(void *p) {
    SillFeed *f = p;
    int64_t at = 4800;
    float block[480];
    while (!atomic_load(&done)) {
        if (at - SillFeedNext(f) > 20000) continue;
        for (int i = 0; i < 480; i++) block[i] = (float)((at + i) % 8388608);
        SillFeedWrite(f, block, 480, at);
        at += 480;
    }
    return NULL;
}

int main(void) {
    for (int i = 0; i < 60000; i++) in[i] = (float)(i + 1);
    int64_t sample; uint64_t host;

    SillFeed *f = SillFeedMake();
    CHECK(!SillFeedReading(f, &sample, &host), "no reading before the first cycle");
    CHECK(SillFeedNext(f) == 0, "it begins at 0");
    CHECK(SillFeedWrite(f, in, 480, 100) == 0, "written ahead, before the first cycle");
    SillFeedRender(f, 5000, 77, out, 128);
    CHECK(is(out, 100, 0, 0) && is(out + 100, 28, 1, 1), "silence, then the sound at its place, whatever the device's own count");
    CHECK(SillFeedReading(f, &sample, &host) && sample == 0 && host == 77, "the cycle's first sample and its time");
    SillFeedRender(f, 5128, 78, out, 512);
    CHECK(is(out, 452, 29, 1) && is(out + 452, 60, 0, 0), "it goes on without a break, then silence");
    CHECK(SillFeedReading(f, &sample, &host) && sample == 128 && host == 78 && SillFeedNext(f) == 640, "the next cycle's");
    CHECK(SillFeedWrite(f, in, 100, 600) == 40, "what has gone out is late, and counted");
    SillFeedRender(f, 5640, 79, out, 128);
    CHECK(is(out, 60, 41, 1) && is(out + 60, 68, 0, 0), "the rest of it is heard at its place");
    // A cycle the device left out.
    SillFeedWrite(f, in, 1152, 768);
    SillFeedRender(f, 6024, 80, out, 128);
    CHECK(is(out, 128, 257, 1) && SillFeedNext(f) == 1152, "a cycle left out: the sound keeps its time");
    // The device's count begun again, or far off: the timeline goes on.
    SillFeedRender(f, 10, 81, out, 128);
    CHECK(is(out, 128, 385, 1) && SillFeedNext(f) == 1280, "the device's count begun again");
    SillFeedRender(f, 1e9, 82, out, 128);
    CHECK(is(out, 128, 513, 1), "the device's count far off");
    SillFeedRender(f, 1e9 + 128, 83, out, 128);
    CHECK(is(out, 128, 641, 1), "and on from there");
    // Its count begun again, then a cycle left out: the sound keeps its time from the new count.
    SillFeedRender(f, 0, 83, out, 128);
    SillFeedRender(f, 256, 83, out, 128);
    CHECK(is(out, 128, 1025, 1) && SillFeedNext(f) == 1920, "a cycle left out after the count began again");
    // A ring ahead is not here and now.
    SillFeedWrite(f, in, 128, SillFeedNext(f) + 65536);
    SillFeedRender(f, 384, 83, out, 128);
    CHECK(is(out, 128, 0, 0), "a ring ahead: not heard now");
    // Cycles left out just as the places of older sound come within reach again.
    int64_t old = SillFeedNext(f);
    SillFeedWrite(f, in, 1024, old);
    double d = 512;
    while (SillFeedNext(f) < old + 65536 - kSillFeedAhead) { SillFeedRender(f, d, 83, out, 128); d += 128; }
    d += 1024;
    bool once = true;
    while (SillFeedNext(f) < old + 65536 + 2048) { SillFeedRender(f, d, 83, out, 128); once = once && is(out, 128, 0, 0); d += 128; }
    CHECK(once, "cycles left out: nothing old is heard a ring later");
    SillFeedRender(f, 1e9 + 256, 83, out, 128);
    // Too far ahead.
    int64_t next = SillFeedNext(f);
    SillFeedWrite(f, in, 60000, next);
    double device = 1e9 + 384;
    bool whole = true, silent = true;
    for (int64_t s = 0; s < 131072; s += 128, device += 128) {
        SillFeedRender(f, device, 84, out, 128);
        if (s + 128 <= kSillFeedAhead) whole = whole && is(out, 128, (float)(s + 1), 1); else silent = silent && is(out, 128, 0, 0);
    }
    CHECK(whole, "a second ahead is all heard");
    CHECK(silent, "past it nothing, and nothing a second time a ring later");
    SillFeedWrite(f, in, 100, -50); SillFeedWrite(f, in, 100, INT64_MAX - 200);
    SillFeedRender(f, device, 85, out, 128);
    CHECK(is(out, 128, 0, 0), "a place long gone, or never to come, is nowhere");
    SillFeedFree(f);

    // Two threads: every sample at its own place or silence, never another's.
    f = SillFeedMake();
    pthread_t t;
    pthread_create(&t, NULL, writer, f);
    int64_t wrong = 0, heard = 0;
    for (int64_t s = 0; s < 48000 * 60; s += 128) {
        SillFeedRender(f, (double)s, (uint64_t)s + 1, out, 128);
        for (int i = 0; i < 128; i++) if (out[i] != 0) { heard++; if (out[i] != (float)((s + i) % 8388608)) wrong++; }
        if (SillFeedReading(f, &sample, &host) && host != (uint64_t)sample + 1) wrong++;
        struct timespec nap = {0, 20000};
        nanosleep(&nap, NULL);
    }
    atomic_store(&done, true);
    pthread_join(t, NULL);
    CHECK(wrong == 0 && heard > 48000 * 30, "a minute with a writer beside it: every sample at its place");
    SillFeedFree(f);
    printf("mic-feed: %d checks, %d failed\n", checks, failed);
    return failed ? 1 : 0;
}
