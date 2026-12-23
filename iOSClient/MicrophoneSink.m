#import "MicrophoneSink.h"
#include <mach/mach.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// One writer, the engine's real-time thread; one reader, ours. The writer never waits, allocates or locks: a full ring
// drops the buffer, and the gap in the host times says so to what reads it. The room is a second at 48 kHz.
enum { kFrames = 65536, kBuffers = 512 };

typedef struct {
    float samples[kFrames];
    struct { uint64_t start, hostTime; uint32_t count; } buffers[kBuffers];
    _Atomic uint64_t framesWritten, framesRead, written, read;
    _Atomic bool stopped;
    semaphore_t wake;
} Ring;

/// Owns the ring for as long as the node's block or the reader thread may touch it.
@interface MicrophoneRing : NSObject {
@public
    Ring *ring;
}
@end

@implementation MicrophoneRing
- (instancetype)init {
    if ((self = [super init])) {
        ring = calloc(1, sizeof(Ring));
        if (!ring) return nil;
        if (semaphore_create(mach_task_self(), &ring->wake, SYNC_POLICY_FIFO, 0) != KERN_SUCCESS) { free(ring); ring = NULL; return nil; }
    }
    return self;
}
- (void)dealloc {
    if (ring) { semaphore_destroy(mach_task_self(), ring->wake); free(ring); }
}
@end

static void Take(Ring *r, const AudioTimeStamp *at, uint32_t count, const AudioBufferList *data) {
    const float *in = data->mNumberBuffers > 0 ? data->mBuffers[0].mData : NULL;
    const uint32_t stride = in ? data->mBuffers[0].mNumberChannels : 0;
    if (!in || stride == 0 || count == 0) return;
    const uint64_t frames = atomic_load_explicit(&r->framesWritten, memory_order_relaxed);
    const uint64_t n = atomic_load_explicit(&r->written, memory_order_relaxed);
    if (count > kFrames - (frames - atomic_load_explicit(&r->framesRead, memory_order_acquire))
        || n - atomic_load_explicit(&r->read, memory_order_acquire) >= kBuffers) return;
    for (uint32_t i = 0; i < count; i++) r->samples[(frames + i) % kFrames] = in[i * stride];
    r->buffers[n % kBuffers].start = frames;
    r->buffers[n % kBuffers].hostTime = (at->mFlags & kAudioTimeStampHostTimeValid) ? at->mHostTime : mach_absolute_time();
    r->buffers[n % kBuffers].count = count;
    atomic_store_explicit(&r->framesWritten, frames + count, memory_order_relaxed);
    atomic_store_explicit(&r->written, n + 1, memory_order_release);
    semaphore_signal(r->wake);
}

@implementation MicrophoneSink {
    MicrophoneRing *_ring;
}

- (instancetype)initWithHeard:(void (^)(const float *, uint32_t, uint64_t))heard {
    if ((self = [super init])) {
        MicrophoneRing *owner = [MicrophoneRing new];
        if (!owner) return nil;
        _ring = owner;
        if (@available(iOS 27.0, *)) {
            _node = [[AVAudioSinkNode alloc] initWithRealtimeSafeReceiverBlock:^OSStatus(const AudioTimeStamp *at, AVAudioFrameCount count, const AudioBufferList *data) {
                Take(owner->ring, at, count, data);
                return noErr;
            }];
        } else {
            _node = [[AVAudioSinkNode alloc] initWithReceiverBlock:^OSStatus(const AudioTimeStamp *at, AVAudioFrameCount count, const AudioBufferList *data) {
                Take(owner->ring, at, count, data);
                return noErr;
            }];
        }
        void (^hand)(const float *, uint32_t, uint64_t) = [heard copy];
        NSThread *reader = [[NSThread alloc] initWithBlock:^{ [MicrophoneSink read:owner heard:hand]; }];
        reader.name = @"sill.mic.reader";
        reader.qualityOfService = NSQualityOfServiceUserInteractive;
        [reader start];
    }
    return self;
}

- (void)dealloc { [self stop]; }

- (void)stop {
    atomic_store(&_ring->ring->stopped, true);
    semaphore_signal(_ring->ring->wake);
}

+ (void)read:(MicrophoneRing *)owner heard:(void (^)(const float *, uint32_t, uint64_t))heard {
    Ring *r = owner->ring;
    float *whole = NULL;
    uint32_t room = 0;
    while (!atomic_load(&r->stopped)) {
        if (semaphore_wait(r->wake) != KERN_SUCCESS) continue;
        uint64_t n = atomic_load_explicit(&r->read, memory_order_relaxed);
        while (n < atomic_load_explicit(&r->written, memory_order_acquire) && !atomic_load(&r->stopped)) @autoreleasepool {
            const uint64_t start = r->buffers[n % kBuffers].start;
            const uint32_t count = r->buffers[n % kBuffers].count, at = start % kFrames;
            const float *samples = r->samples + at;
            if (at + count > kFrames) {
                // It wraps: put together in memory of its own.
                if (room < count) { free(whole); whole = malloc(count * sizeof(float)); room = whole ? count : 0; }
                if (!whole) break;
                memcpy(whole, r->samples + at, (kFrames - at) * sizeof(float));
                memcpy(whole + (kFrames - at), r->samples, (at + count - kFrames) * sizeof(float));
                samples = whole;
            }
            heard(samples, count, r->buffers[n % kBuffers].hostTime);
            n += 1;
            atomic_store_explicit(&r->framesRead, start + count, memory_order_release);
            atomic_store_explicit(&r->read, n, memory_order_release);
        }
    }
    free(whole);
}

@end
