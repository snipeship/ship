#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

/// The microphone's sound from the audio engine's real-time thread to an ordinary one (docs/iphone-mic-camera-plan.md): an
/// AVAudioSinkNode whose block copies each buffer into a ring and wakes a reader thread, which hands it on. No tap: a tap
/// gives 100 ms at a time, a sink the hardware's own few. Objective-C, since Swift may not run on that thread.
@interface MicrophoneSink : NSObject

/// Connect the engine's input to it, at the input's own rate.
@property (nonatomic, readonly) AVAudioSinkNode *node;

/// `heard`: each buffer's first channel, its frames and the host time (ticks) of the first, in order, on the reader thread.
- (instancetype)initWithHeard:(void (^)(const float *samples, uint32_t count, uint64_t hostTime))heard;
- (instancetype)init NS_UNAVAILABLE;

/// Once the engine has stopped: nothing more is handed on.
- (void)stop;

@end

NS_ASSUME_NONNULL_END
