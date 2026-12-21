import AVFoundation
import CoreImage
import Metal
import VideoToolbox

struct Framing: Codable, Equatable {
    var turn = 0
    var aspect = "16:9"
    var fit = false
    var mirror = false
    var scale = 1.0
    var x = 0.0
    var y = 0.0
    static let canvas = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    static let ratios = ["16:9", "4:3", "1:1", "9:16"]
    var aperture: CGRect {
        let width: CGFloat = ["16:9": 1920, "4:3": 1440, "1:1": 1080, "9:16": 608][aspect] ?? 1920
        return CGRect(x: (1920 - width) / 2, y: 0, width: width, height: 1080)
    }
    func compose(_ input: CIImage) -> CIImage {
        var image = input.oriented([.up, .right, .down, .left][turn])
        if mirror { image = image.oriented(.upMirrored) }
        let area = aperture
        let w = area.width / image.extent.width
        let h = area.height / image.extent.height
        let k = (fit ? min(w, h) : max(w, h)) * scale
        image = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let box = image.extent
        let dx = area.midX - box.midX - x * abs(box.width - area.width) / 2
        let dy = area.midY - box.midY + y * abs(box.height - area.height) / 2
        return image.transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: area).composited(over: CIImage(color: .black).cropped(to: Self.canvas))
    }
}

final class PicturePipeline {
    private var frames = 0
    private let context: CIContext
    let processor: String
    private(set) var renderMS = 0.0
    private let space = CGColorSpaceCreateDeviceRGB()
    private var decoder: VTDecompressionSession?
    private var pool: CVPixelBufferPool?
    private var format: CMVideoFormatDescription?
    init() throws {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let device = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: device, options: options)
            processor = device.name
        } else {
            context = CIContext(options: options)
            processor = "Core Image"
        }
        let attrs: [CFString: Any] = [
            kCVPixelBufferWidthKey: 1920, kCVPixelBufferHeightKey: 1080,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary,
        ]
        try check(CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool))
    }
    deinit { if let decoder { VTDecompressionSessionInvalidate(decoder) } }

    func decode(_ packet: CMSampleBuffer) throws -> CVPixelBuffer? {
        if decoder == nil {
            try check(
                VTDecompressionSessionCreate(
                    allocator: nil, formatDescription: packet.formatDescription!,
                    decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil,
                    decompressionSessionOut: &decoder))
        }
        var image: CVPixelBuffer?
        // Synchronous decode, no reordering (the phone sends no B frames).
        try check(
            VTDecompressionSessionDecodeFrame(decoder!, sampleBuffer: packet, flags: [], infoFlagsOut: nil) {
                status, _, buffer, _, _ in if status == noErr { image = buffer }
            })
        return image
    }

    func render(
        _ image: CVPixelBuffer, _ timestamp: CMTime, _ framing: Framing, _ lighting: Lighting = Lighting(),
        split: Double? = nil
    ) throws -> CMSampleBuffer? {
        let begin = CACurrentMediaTime()
        var buffer: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey: 8] as CFDictionary
        let result = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool!, limit, &buffer)
        if result == kCVReturnWouldExceedAllocationThreshold { return nil }
        try check(result)
        let original = CIImage(cvPixelBuffer: image)
        var resultImage = framing.compose(lighting.apply(original))
        if let split {
            let left = CGRect(x: 0, y: 0, width: (1920 * split).rounded(), height: 1080)
            resultImage = framing.compose(original).cropped(to: left).composited(over: resultImage)
        }
        let dest = CIRenderDestination(pixelBuffer: buffer!)
        dest.colorSpace = space
        let task = try context.startTask(toRender: resultImage, from: Framing.canvas, to: dest, at: .zero)
        _ = try task.waitUntilCompleted()
        renderMS = (CACurrentMediaTime() - begin) * 1000
        frames += 1
        if frames % 90 == 0 && CommandLine.arguments.contains("--check-preview") {
            print("Decoded", levels(image), "framed", levels(buffer))
        }
        if format == nil {
            try check(
                CMVideoFormatDescriptionCreateForImageBuffer(
                    allocator: nil, imageBuffer: buffer!, formatDescriptionOut: &format))
        }
        var timing = CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: timestamp, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        try check(
            CMSampleBufferCreateReadyWithImageBuffer(
                allocator: nil, imageBuffer: buffer!, formatDescription: format!,
                sampleTiming: &timing, sampleBufferOut: &sample))
        return sample
    }
}

// Sparse luma statistics only. No frames are retained or written to disk.
struct Levels: CustomStringConvertible {
    let low, mean, high: Int
    var visible: Bool { high - low > 5 }
    var description: String { "min/avg/max \(low)/\(mean)/\(high)" }
}

func levels(_ buffer: CVPixelBuffer?) -> Levels {
    guard let buffer else { return Levels(low: 0, mean: 0, high: 0) }
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let planar = CVPixelBufferIsPlanar(buffer)
    let bytes = planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer)
    guard let pixels = bytes?.assumingMemoryBound(to: UInt8.self) else {
        return Levels(low: 0, mean: 0, high: 0)
    }
    let row = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
    var values = [Int]()
    for y in stride(from: 10, to: CVPixelBufferGetHeight(buffer), by: 23) {
        for x in stride(from: 10, to: CVPixelBufferGetWidth(buffer), by: 23) {
            let i = y * row + (planar ? x : x * 4 + 1)
            values.append(Int(pixels[i]))
        }
    }
    return Levels(low: values.min()!, mean: values.reduce(0, +) / values.count, high: values.max()!)
}
