import AVFoundation
import VideoToolbox

enum Failure: Error { case disconnected, malformed, codec(OSStatus) }
func check(_ code: OSStatus) throws {
    if code != noErr { throw Failure.codec(code) }
}

final class Receiver {
    let fd: Int32
    var usb: DirectUSB?
    var format: CMVideoFormatDescription?
    var sps = [UInt8]()
    var pps = [UInt8]()

    init(port: UInt16) throws {
        if port == 0 {
            fd = -1
            usb = try DirectUSB()
            return
        }
        fd = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = port.bigEndian
        let descriptor = fd
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { throw Failure.disconnected }
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    deinit { if fd >= 0 { close(fd) } }
    func stop() { if let usb { usb.stop() } else { shutdown(fd, SHUT_RDWR) } }
    func send(_ line: String) {
        if let usb { usb.send(line); return }
        let bytes = Array((line + "\n").utf8)
        if write(fd, bytes, bytes.count) != bytes.count { stop() }
    }
    func readBytes(_ n: Int) throws -> [UInt8] {
        guard n > 0, n < 8_388_608 else { throw Failure.malformed }
        if let usb { return try usb.read(n) }
        var data = [UInt8](repeating: 0, count: n)
        guard recv(fd, &data, n, MSG_WAITALL) == n else { throw Failure.disconnected }
        return data
    }
    var controls: (([String]) -> Void)?
    func hello(count: Int = 7) throws -> [String] {
        var line = [UInt8]()
        while line.count < 256 {
            let byte = try readBytes(1)[0]
            if byte == 10 { break }
            line.append(byte)
        }
        let fields = String(decoding: line, as: UTF8.self).components(separatedBy: " ")
        guard fields.count == count, fields.first == "LB1" else { throw Failure.malformed }
        return fields
    }

    // One MediaCodec access unit per packet. Convert Annex B to AVCC.
    func next() throws -> CMSampleBuffer? {
        let size = try readBytes(4).reduce(0) { ($0 << 8) | Int($1) }
        if size == 0 {
            let state = try hello(count:8)
            controls?(state)
            return nil
        }
        let bytes = try readBytes(size)
        var start = 0, zeros = 0
        var frame = Data()
        for i in 0...size {
            if i < size && bytes[i] == 0 { zeros += 1; continue }
            if i == size || (bytes[i] == 1 && zeros >= 2) {
                let end = i - zeros
                if end > start {
                    let unit = bytes[start..<end]
                    switch bytes[start] & 31 {
                    case 7: sps = Array(unit)
                    case 8: pps = Array(unit)
                    case 1, 5:
                        var length = UInt32(unit.count).bigEndian
                        withUnsafeBytes(of: &length) { frame.append(contentsOf: $0) }
                        frame.append(contentsOf: unit)
                    default: break
                    }
                }
                start = i + 1
            }
            zeros = 0
        }
        guard !frame.isEmpty else { return nil }
        if format == nil {
            guard !sps.isEmpty, !pps.isEmpty else { throw Failure.malformed }
            try sps.withUnsafeBufferPointer { a in
                try pps.withUnsafeBufferPointer { b in
                    try check(CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: nil, parameterSetCount: 2, parameterSetPointers: [a.baseAddress!, b.baseAddress!],
                        parameterSetSizes: [a.count,b.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format))
                }
            }
        }
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: frame.count,
            blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: frame.count, flags: 0, blockBufferOut: &block))
        try frame.withUnsafeBytes {
            try check(CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: frame.count))
        }
        var sample: CMSampleBuffer?
        var time = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        try check(CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &time,
            sampleSizeEntryCount: 1, sampleSizeArray: [frame.count], sampleBufferOut: &sample))
        return sample
    }
}
