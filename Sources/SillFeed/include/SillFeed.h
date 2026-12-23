#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#include <stdint.h>

// A device's microphone into Ship Microphone's hidden feed: a second of 48 kHz mono sound written at its place on a timeline
// by one thread, and read by the device's own IO thread. No AVAudioEngine: it says its configuration changed at most of its
// starts on such a device, stopping itself each time (2026-12-22). C, since the IO thread may not wait, allocate or lock.
CF_ASSUME_NONNULL_BEGIN

typedef struct SillFeed SillFeed;

/// How far ahead of what has gone out a sample may be written, in frames.
enum { kSillFeedAhead = 48000 };

SillFeed *_Nullable SillFeedMake(void);
/// Stops it first if it runs.
void SillFeedFree(SillFeed *feed);

/// Runs it on `device`, from the timeline's sample 0. One start for each SillFeed.
OSStatus SillFeedStart(SillFeed *feed, AudioObjectID device);

/// `count` samples whose first belongs at `at`. Frames whose place has gone out are left out and their number returned;
/// frames too far ahead are left out too. One thread at a time.
uint32_t SillFeedWrite(SillFeed *feed, const float *samples, uint32_t count, int64_t at);

/// The next sample to go out.
int64_t SillFeedNext(const SillFeed *feed);

/// The last IO cycle's first sample and the host time (ticks) it goes out at; false before the first.
bool SillFeedReading(const SillFeed *feed, int64_t *sample, uint64_t *hostTime);

/// An IO cycle, as the device's thread makes it: `frames` samples for the device's sample `deviceSample`.
void SillFeedRender(SillFeed *feed, double deviceSample, uint64_t hostTime, float *out, uint32_t frames);

CF_ASSUME_NONNULL_END
