#include "SillFeed.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// The ring is longer than what may be written ahead, by a third of a second: a place is cleared only as it comes within
// reach again, so a writer held up in the middle of a write leaves nothing behind to be heard a ring later.
enum { kRing = 65536 };

struct SillFeed {
    _Atomic float ring[kRing];
    _Atomic int64_t next;
    // The last cycle, odd `cycle` while it is written.
    _Atomic uint64_t cycle, hostTime;
    _Atomic int64_t sample;
    // The IO thread's own: the device's sample where the timeline's 0 is.
    bool started;
    double zero;
    AudioObjectID device;
    AudioDeviceIOProcID proc;
};

SillFeed *SillFeedMake(void) { return calloc(1, sizeof(SillFeed)); }

static OSStatus Cycle(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *in, const AudioTimeStamp *inTime,
                      AudioBufferList *out, const AudioTimeStamp *outTime, void *feed) {
    (void)device; (void)now; (void)in; (void)inTime;
    for (UInt32 i = 0; i < out->mNumberBuffers; i++) memset(out->mBuffers[i].mData, 0, out->mBuffers[i].mDataByteSize);
    if (out->mNumberBuffers > 0 && out->mBuffers[0].mNumberChannels == 1) {
        SillFeedRender(feed, outTime->mSampleTime, outTime->mHostTime, out->mBuffers[0].mData, out->mBuffers[0].mDataByteSize / sizeof(float));
    }
    return noErr;
}

OSStatus SillFeedStart(SillFeed *f, AudioObjectID device) {
    if (f->proc) return kAudioHardwareIllegalOperationError;
    OSStatus status = AudioDeviceCreateIOProcID(device, Cycle, f, &f->proc);
    if (status != noErr) { f->proc = NULL; return status; }
    f->device = device;
    status = AudioDeviceStart(device, f->proc);
    if (status != noErr) { AudioDeviceDestroyIOProcID(device, f->proc); f->proc = NULL; }
    return status;
}

void SillFeedFree(SillFeed *f) {
    if (f->proc) {
        AudioDeviceStop(f->device, f->proc);
        AudioDeviceDestroyIOProcID(f->device, f->proc);
    }
    free(f);
}

void SillFeedRender(SillFeed *f, double deviceSample, uint64_t hostTime, float *out, uint32_t frames) {
    const int64_t was = atomic_load_explicit(&f->next, memory_order_relaxed);
    if (!f->started) { f->started = true; f->zero = deviceSample; }
    // A cycle the device left out: the timeline goes on with the device's clock, so later sound keeps its time.
    int64_t at = llround(deviceSample - f->zero);
    if (at < was || at - was > kRing) { f->zero = deviceSample - (double)was; at = was; }
    const int64_t next = at + frames;
    for (int64_t s = was; s < next; s++) atomic_store_explicit(&f->ring[(s + kSillFeedAhead) % kRing], 0.f, memory_order_relaxed);
    atomic_store_explicit(&f->next, next, memory_order_release);
    for (uint32_t i = 0; i < frames; i++) out[i] = atomic_load_explicit(&f->ring[(at + i) % kRing], memory_order_relaxed);
    const uint64_t c = atomic_load_explicit(&f->cycle, memory_order_relaxed);
    atomic_store_explicit(&f->cycle, c + 1, memory_order_relaxed);
    atomic_thread_fence(memory_order_release);
    atomic_store_explicit(&f->sample, at, memory_order_relaxed);
    atomic_store_explicit(&f->hostTime, hostTime, memory_order_relaxed);
    atomic_store_explicit(&f->cycle, c + 2, memory_order_release);
}

int64_t SillFeedNext(const SillFeed *f) { return atomic_load_explicit(&f->next, memory_order_acquire); }

uint32_t SillFeedWrite(SillFeed *f, const float *samples, uint32_t count, int64_t at) {
    const int64_t next = SillFeedNext(f), end = next + kSillFeedAhead;
    uint32_t late = 0;
    for (uint32_t i = 0; i < count; i++) {
        const int64_t s = at + i;
        if (s < next) { late++; continue; }
        if (s >= end) break;
        atomic_store_explicit(&f->ring[s % kRing], samples[i], memory_order_relaxed);
    }
    return late;
}

bool SillFeedReading(const SillFeed *f, int64_t *sample, uint64_t *hostTime) {
    for (int tries = 0; tries < 100; tries++) {
        const uint64_t c = atomic_load_explicit(&f->cycle, memory_order_acquire);
        if (c == 0) return false;
        if (c & 1) continue;
        const int64_t s = atomic_load_explicit(&f->sample, memory_order_relaxed);
        const uint64_t h = atomic_load_explicit(&f->hostTime, memory_order_relaxed);
        atomic_thread_fence(memory_order_acquire);
        if (atomic_load_explicit(&f->cycle, memory_order_relaxed) == c) { *sample = s; *hostTime = h; return true; }
    }
    return false;
}
