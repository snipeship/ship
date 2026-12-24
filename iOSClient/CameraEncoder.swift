import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// One HEVC encoder for the camera's pictures, at one of CameraFormat's sizes: real time, no B-frames, each picture out before
/// the next goes in, whole pictures only when asked. A smaller rung is a new encoder, which scales what it is given. Not
/// thread-safe: CameraLink calls it on its queue; `done` comes on VideoToolbox's. Plain VideoToolbox, so Scripts/camera-check
/// runs it on a Mac, in software.
final class CameraEncoder {
    struct Output {
        /// The access unit, a 4-byte length before each NAL unit.
        let unit: Data
        let key: Bool
        /// A whole picture's VPS, SPS and PPS.
        let sets: [Data]
    }

    let width: Int, height: Int
    private let session: VTCompressionSession
    private var bitrate = 0, keyBytes = 0

    init?(width: Int, height: Int, fps: Int, software: Bool = false) {
        self.width = width; self.height = height
        let spec = software ? [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: false] as CFDictionary : nil
        var made: VTCompressionSession?
        guard VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_HEVC, encoderSpecification: spec,
                                         imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made) == noErr, let made else { return nil }
        session = made
        func set(_ k: CFString, _ v: CFTypeRef) { VTSessionSetProperty(made, key: k, value: v) }
        set(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main_AutoLevel)
        set(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        set(kVTCompressionPropertyKey_MaxFrameDelayCount, 0 as CFNumber)
        set(kVTCompressionPropertyKey_MaxKeyFrameInterval, 1_000_000 as CFNumber)
        set(kVTCompressionPropertyKey_ExpectedFrameRate, fps as CFNumber)
        set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, kCFBooleanTrue)
        // A picture of another shape is fitted, never stretched.
        set(kVTCompressionPropertyKey_PixelTransferProperties, [kVTPixelTransferPropertyKey_ScalingMode: kVTScalingMode_Letterbox] as CFDictionary)
        VTCompressionSessionPrepareToEncodeFrames(made)
    }

    deinit { VTCompressionSessionInvalidate(session) }

    /// The going rate, and what a tenth of a second may hold, which is what keeps a whole picture small: it starts soft and
    /// sharpens over the next few.
    func set(bitrate b: Int, keyBytes k: Int) {
        guard abs(b - bitrate) > bitrate / 50 || k != keyBytes && abs(k - keyBytes) > 500 else { return }
        bitrate = b; keyBytes = k
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: b as CFNumber)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: [k + b / 80, 0.1, b * 3 / 16, 1] as CFArray)
    }

    /// False: `done` never comes. `done` with nil: the encoder left the picture out.
    func encode(_ image: CVPixelBuffer, at pts: CMTime, whole: Bool, done: @escaping (Output?) -> Void) -> Bool {
        let how = whole ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        return VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: pts, duration: .invalid, frameProperties: how, infoFlagsOut: nil) { status, flags, sample in
            done(status == noErr && !flags.contains(.frameDropped) ? sample.flatMap(Self.output) : nil)
        } == noErr
    }

    private static func output(_ s: CMSampleBuffer) -> Output? {
        guard let block = CMSampleBufferGetDataBuffer(s) else { return nil }
        let first = (CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: false) as? [[CFString: Any]])?.first
        let key = first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
        let n = CMBlockBufferGetDataLength(block)
        var unit = Data(count: n)
        guard n > 0, unit.withUnsafeMutableBytes({ CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }) == noErr else { return nil }
        guard key else { return Output(unit: unit, key: false, sets: []) }
        guard let f = CMSampleBufferGetFormatDescription(s) else { return nil }
        var count = 0, sets: [Data] = []
        CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil, parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil)
        for i in 0..<count {
            var p: UnsafePointer<UInt8>?, size = 0
            guard CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p, parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil) == noErr, let p else { return nil }
            sets.append(Data(bytes: p, count: size))
        }
        return sets.isEmpty ? nil : Output(unit: unit, key: true, sets: sets)
    }
}
