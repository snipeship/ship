import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// Ship Camera's still while there is no picture: one line of words on near black, drawn straight into the brightness plane
/// of an NV12 buffer. Compiled into the feeder and into the extension.
enum CameraCard {
    static let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

    static func buffer(width: Int, height: Int) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, pixelFormat, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        return made
    }

    static func draw(_ words: String, width: Int, height: Int) -> CVPixelBuffer? {
        guard let made = buffer(width: width, height: height) else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let luma = CVPixelBufferGetBaseAddressOfPlane(made, 0), let chroma = CVPixelBufferGetBaseAddressOfPlane(made, 1),
              let c = CGContext(data: luma, width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(made, 0),
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        memset(chroma, 0x80, CVPixelBufferGetBytesPerRowOfPlane(made, 1) * CVPixelBufferGetHeightOfPlane(made, 1))
        c.setFillColor(gray: 0.1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard !words.isEmpty else { return made }
        let size = CGFloat(height) * 0.05
        let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.75, alpha: 1)]))
        let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        c.textPosition = CGPoint(x: (CGFloat(width) - b.width) / 2 - b.minX, y: (CGFloat(height) - b.height) / 2 - b.minY)
        CTLineDraw(line, c)
        return made
    }
}
