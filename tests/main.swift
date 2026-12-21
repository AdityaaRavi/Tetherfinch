// Validate the actual output buffer and the local comparison independently.
import AVFoundation
import CoreImage

// Red on the left and blue on the right make rotation direction and mirroring observable.
let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(
    to: CGRect(x: 0, y: 0, width: 960, height: 1080))
let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: Framing.canvas)
let chart = red.composited(over: blue)
let context = CIContext()
var framing = Framing()
func pixel(_ x: Int, _ y: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: 4)
    context.render(
        framing.compose(chart), toBitmap: &bytes, rowBytes: 4,
        bounds: CGRect(x: x, y: y, width: 1, height: 1),
        format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    return bytes
}
precondition(pixel(100, 500)[0] > 240)
framing.mirror = true
precondition(pixel(100, 500)[2] > 240)
framing.mirror = false
framing.turn = 1
framing.fit = true
precondition(pixel(960, 930)[0] > 240 && pixel(960, 150)[2] > 240)
precondition(pixel(100, 100) == [0, 0, 0, 255])
framing.fit = false
framing.turn = 0
framing.aspect = "1:1"
framing.x = 1
precondition(pixel(800, 500)[2] > 240)
framing.x = -1
precondition(pixel(1100, 500)[0] > 240)
for ratio in Framing.ratios {
    framing.aspect = ratio
    for turn in 0..<4 {
        framing.turn = turn
        precondition(framing.compose(chart).extent == Framing.canvas)
    }
}
print("Framing checks passed")

// Lighting and preset round trips.
let storeID = "dev.tetherfinch.tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: storeID)!
var studio = Studio()
studio.adjustments = Lighting.examples[1].1
studio.cameraEV = -0.3
studio.save("Desk lamp")
precondition(!studio.dirty)
studio.persist(defaults)
precondition(Studio.restore(defaults) == studio)
studio.adjustments.warmth = 40
precondition(studio.dirty)
studio.save("Desk lamp", replacing: studio.selected)
precondition(!studio.dirty && studio.library.count == 1)
studio.deleteSelected()
precondition(studio.library.isEmpty && studio.selected == nil)
defaults.removePersistentDomain(forName: storeID)
let gray = CIImage(color: CIColor(red: 0.51, green: 0.45, blue: 0.41)).cropped(to: Framing.canvas)
func color(_ settings: Lighting) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let image = settings.apply(gray)
    precondition(image.extent == Framing.canvas)
    context.render(
        image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: 10, y: 10, width: 1, height: 1),
        format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    return bytes
}
let baseline = color(Lighting())
precondition(color(Lighting(exposure: 1))[0] > baseline[0])
precondition(color(Lighting(warmth: 50))[2] < baseline[2])
precondition(color(Lighting(tint: 50))[1] < baseline[1])
for example in Lighting.examples { precondition(color(example.1) != baseline) }
print("Lighting and preset checks passed")

let pipeline = try PicturePipeline()
var target: CVPixelBuffer?
precondition(
    CVPixelBufferCreate(
        nil, 1920, 1080, kCVPixelFormatType_32BGRA,
        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &target) == kCVReturnSuccess)
let input = target!
func rgb(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> [UInt8] {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    let i = y * CVPixelBufferGetBytesPerRow(buffer) + 4 * x
    return [bytes[i + 2], bytes[i + 1], bytes[i]]
}
context.render(
    chart.oriented(.right).transformed(by: CGAffineTransform(scaleX: 1920.0 / 1080, y: 1080.0 / 1920)),
    to: input)
let upright = try pipeline.render(input, .zero, Framing())!.imageBuffer!
precondition(rgb(upright, 960, 100) == rgb(input, 960, 100))
precondition(rgb(upright, 960, 900) == rgb(input, 960, 900))
context.render(gray, to: input)
let bright = Lighting(exposure: 1)
let output = try pipeline.render(input, .zero, Framing(), bright)!.imageBuffer!
let comparison = try pipeline.render(input, .zero, Framing(), bright, split: 0.25)!.imageBuffer!
precondition(rgb(comparison, 100, 500)[0] + 10 < rgb(comparison, 600, 500)[0])
precondition(rgb(output, 100, 500) == rgb(comparison, 600, 500))
print("Orientation and preview-only split passed")

// The camera may change EV granularity or zoom bounds on a lens switch.
let greeting = try CameraControls(line: "TF1 1.0 8.0 -20 20 0.1 true")
precondition(greeting.zoom == 1 && greeting.supportsLock)
precondition(greeting.exposureIndex(for: 0.6) == 6)
let report = try CameraControls(line: "TF1 0.5 3 -2 2 0.5 false 1.5", report: true)
precondition(report.zoom == 1.5 && !report.supportsLock)
precondition(report.exposureIndex(for: 0.6) == 1)
precondition(report.exposureIndex(for: -3) == -2)
let fixed = try CameraControls(line: "TF1 1 1 0 0 0 false")
precondition(fixed.exposureIndex(for: 1) == 0)
for invalid in [
    "TF1", "LB2 1 2 0 0 0 true", "TF1 1 inf -1 1 1 true",
    "TF1 2 1 -1 1 1 true", "TF1 1 2 3 4 1 true",
    "TF1 1 2 -1 1 nan true", "TF1 1 2 -1 1 0 true",
    "TF1 1 2 -1 1 1 unknown", "TF1 1 2 -1 1 1 true 3",
] {
    precondition((try? CameraControls(line: invalid)) == nil)
    precondition((try? CameraControls(line: invalid, report: true)) == nil)
}
print("Camera greeting and lens change checks passed")

// Discovery may change order when Wi-Fi and USB devices appear and disappear.
let phoneA = PhoneChoice(id: "a", name: "iPhone")
let phoneB = PhoneChoice(id: "b", name: "iPhone")
precondition(PhoneChoice.selected(in: [], preferred: "") == nil)
precondition(PhoneChoice.selected(in: [phoneA], preferred: "") == phoneA)
precondition(PhoneChoice.selected(in: [phoneA, phoneB], preferred: "") == nil)
precondition(PhoneChoice.selected(in: [phoneB, phoneA], preferred: "a") == phoneA)
precondition(PhoneChoice.selected(in: [phoneB], preferred: "a") == nil)
precondition(CameraSource.android.layoutKey != CameraSource.iphone.layoutKey)

let inbox = LatestFrame()
let first = try pipeline.render(input, .zero, Framing())!
let second = try pipeline.render(input, CMTime(value: 1, timescale: 30), Framing())!
inbox.offer(first)
inbox.offer(second)
let latest = try inbox.take(timeout: 0.1)
precondition(latest === second)
do {
    _ = try inbox.take(timeout: 0.01)
    fatalError("Expected a timeout")
} catch ContinuityError.stalled {}
DispatchQueue.global().asyncAfter(deadline: .now() + 0.01) { inbox.cancel() }
do {
    _ = try inbox.take(timeout: 1)
    fatalError("Stop should interrupt a waiting reader")
} catch Failure.disconnected {}
inbox.offer(first)
do {
    _ = try inbox.take(timeout: 0)
    fatalError("A stopped session accepted another sample")
} catch Failure.disconnected {}
print("Continuity selection, frame replacement, timeout and cancellation passed")
