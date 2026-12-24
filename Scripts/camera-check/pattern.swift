import CoreMedia
import CoreVideo
import Foundation
import StreamProtocol

// TEST ONLY: an iPhone's camera without the iPhone: a moving pattern through the app's own CameraEncoder (in software) and
// CameraLink, to a test host on this Mac. Each picture has its number in sixteen blocks along its top.
//   pattern LOG [MBIT DELAYMS LOSS%]     the lane's kind 46 on stdin, a line each time it changes ("-": stop);
//                                        with the three numbers, through a narrow link of its own making
// LOG gets "n seconds" for each picture made, and a line "# kbit/s bitrate pictures skipped state roundtrip late" a second (skipped: the link's, late: the encoder's).

let args = CommandLine.arguments
FileManager.default.createFile(atPath: args[1], contents: nil)
let log = FileHandle(forWritingAtPath: args[1])!
let queue = DispatchQueue(label: "camera", qos: .userInteractive)
var link: CameraLink?, narrow: Narrow?
var last: CameraLane.Address?
var n = 0

/// A room as a hand-held camera sees it: soft shapes that drift, and grain over the middle (over all of it, the software encoder keeps up with a third of the pictures).
let side = 2048
let room: [UInt8] = (0..<side * side).map { i in
    let x = Double(i % side), y = Double(i / side)
    return UInt8(118 + 28 * sin(x / 37 + sin(y / 53) * 2) + 22 * sin(y / 23 + sin(x / 91) * 3) + 8 * sin((x + y) / 5))
}
let grain: [UInt8] = { var s = 7 as UInt32; return (0..<(1 << 20)).map { _ in s = s &* 1664525 &+ 1013904223; return UInt8(s >> 30) } }()

func picture(_ n: Int) -> CVPixelBuffer {
    let w = CameraFormat.width, h = CameraFormat.height
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
    let b = made!
    CVPixelBufferLockBaseAddress(b, [])
    defer { CVPixelBufferUnlockBaseAddress(b, []) }
    let y = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self), r = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
    let c = CVPixelBufferGetBaseAddressOfPlane(b, 1)!, cr = CVPixelBufferGetBytesPerRowOfPlane(b, 1)
    memset(c, 0x80, cr * h / 2)
    for row in 0..<h {
        let p = y + row * r
        if row < h / 8 { for i in 0..<16 { memset(p + i * w / 16, (n >> (15 - i)) & 1 == 1 ? 220 : 30, w / 16) } } else {
            let from = (row + 200 + Int(60 * sin(Double(n) / 25))) * side + 300 + Int(200 * sin(Double(n) / 40)), g = (row * 1301 + n * 7919) % (grain.count - w)
            room.withUnsafeBufferPointer { q in grain.withUnsafeBufferPointer { k in memcpy(p, q.baseAddress! + from, w); if row > 280, row < 440 { for x in 520..<760 { p[x] = p[x] &+ k[g + x] } } } }
        }
    }
    return b
}

/// UDP through a link of `mbit`, `delay` each way and `loss`, its line at most 0.3 s long.
final class Narrow {
    let a = Darwin.socket(AF_INET, SOCK_DGRAM, 0), b: Int32, port: UInt16
    var sources: [DispatchSourceRead] = [], from = sockaddr_in(), free = 0.0
    init(to: Int, mbit: Double, delay: Double, loss: Double) {
        port = CameraLink.loopbackPort(a)!
        b = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        var d = sockaddr_in()
        d.sin_len = 16; d.sin_family = sa_family_t(AF_INET); d.sin_port = UInt16(to).bigEndian; d.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        _ = withUnsafePointer(to: &d) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(b, $0, 16) } }
        for s in [a, b] { _ = fcntl(s, F_SETFL, O_NONBLOCK) }
        sources = [a, b].map { s in
            let r = DispatchSource.makeReadSource(fileDescriptor: s, queue: queue)
            r.setEventHandler { [unowned self] in
                var buf = [UInt8](repeating: 0, count: 2048)
                while true {
                    var f = sockaddr_in(), n = socklen_t(16)
                    let k = withUnsafeMutablePointer(to: &f) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s, &buf, 2048, 0, $0, &n) } }
                    guard k >= 0 else { return }
                    let d = Data(buf[0..<k]), now = ProcessInfo.processInfo.systemUptime
                    if Double.random(in: 0..<100) < loss { continue }
                    if s == a {
                        from = f
                        let start = max(now, free)
                        if start - now > 0.3 { continue }
                        free = start + Double(k + 60) * 8 / (mbit * 1e6)
                        queue.asyncAfter(deadline: .now() + free - now + delay) { _ = d.withUnsafeBytes { send(self.b, $0.baseAddress, k, 0) } }
                    } else {
                        queue.asyncAfter(deadline: .now() + delay) { [self] in
                            _ = d.withUnsafeBytes { q in withUnsafePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(a, q.baseAddress, k, 0, $0, 16) } } }
                        }
                    }
                }
            }
            r.resume()
            return r
        }
    }
    deinit { sources.forEach { $0.cancel() }; close(a); close(b) }
}

// The Mac's first software encoder in a program takes a second or two, an iPhone's own does not: made and dropped beforehand.
let first = CameraEncoder(width: 1280, height: 720, fps: 30, software: true)
_ = first?.encode(picture(0), at: CMTime(value: 1, timescale: 30), whole: true) { _ in }
let ticks = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
ticks.schedule(deadline: .now(), repeating: 1.0 / Double(CameraFormat.fps), leeway: .milliseconds(1))
var bytes = 0
ticks.setEventHandler {
    guard let link else { return }
    n += 1
    let p = picture(n)
    log.write(Data("\(n) \(Date().timeIntervalSince1970)\n".utf8))
    link.offer(p, at: CMClockGetTime(CMClockGetHostTimeClock()))
    if n % 30 == 0 {
        log.write(Data("# \((link.bytes - bytes) * 8 / 1000) \(link.bitrate / 1000) \(link.encoded) \(link.skipped) \(link.state) \(Int(link.roundTrip * 1000)) \(link.late)\n".utf8))
        bytes = link.bytes
    }
}
ticks.resume()

DispatchQueue.global().async {
    while let line = readLine() {
        let word = Wire.decode(CameraWord.self, from: Data(line.utf8))
        queue.async {
            let lane = word?.isWanted == true ? word?.lane : nil
            guard lane != last else { return }
            last = lane
            link?.stop(); link = nil; narrow = nil; bytes = 0
            log.write(Data("! \(Date().timeIntervalSince1970) \(lane == nil ? "stop" : "start")\n".utf8))
            guard let lane else { return }
            let l = CameraLink(address: lane, queue: queue, software: true)
            link = l
            var port = lane.port
            if args.count > 4 { let k = Narrow(to: port, mbit: Double(args[2])!, delay: Double(args[3])! / 1000, loss: Double(args[4])!); narrow = k; port = Int(k.port) }
            l.start(host: "127.0.0.1", port: port)
        }
    }
    exit(0)
}
dispatchMain()
