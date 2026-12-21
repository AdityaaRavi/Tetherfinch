import AVFoundation

enum CameraSource: String, CaseIterable {
    case android = "Android USB"
    case iphone = "iPhone · Continuity Camera"

    var layoutKey: String { self == .iphone ? "layout.iphone" : "layout" }
}

struct PhoneChoice: Identifiable, Equatable {
    let id: String
    let name: String

    // Never silently switch to another person's phone or a virtual camera.
    static func selected(in phones: [PhoneChoice], preferred: String) -> PhoneChoice? {
        if preferred.isEmpty && phones.count == 1 { return phones.first }
        return phones.first { $0.id == preferred }
    }
}

enum ContinuityError: String, LocalizedError {
    case denied = "Allow Tetherfinch in System Settings → Privacy & Security → Camera."
    case missing = "No iPhone available. Lock your iPhone and check Continuity Camera."
    case choose = "Select an available iPhone."
    case unavailable = "Cannot open the iPhone. Close other camera apps and try again."
    case stalled = "iPhone video stopped. Check the connection and restart capture."

    var errorDescription: String? { rawValue }
}

// Keep only the most recent sample while Core Image or the virtual sink is busy.
// Stop must also wake a consumer waiting for a missing first frame.
final class LatestFrame {
    private let condition = NSCondition()
    private var pending: CMSampleBuffer?
    private var ended = false

    func offer(_ sample: CMSampleBuffer) {
        condition.lock()
        defer { condition.unlock() }
        guard !ended else { return }
        pending = sample
        condition.signal()
    }

    func take(timeout: TimeInterval) throws -> CMSampleBuffer {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while !ended && pending == nil {
            if !condition.wait(until: deadline) && pending == nil && !ended {
                throw ContinuityError.stalled
            }
        }
        guard !ended, let sample = pending else { throw Failure.disconnected }
        pending = nil
        return sample
    }

    func cancel() {
        condition.lock()
        ended = true
        pending = nil
        condition.broadcast()
        condition.unlock()
    }
}

final class ContinuityInput: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "dev.tetherfinch.iphone", qos: .userInitiated)
    private let frames = LatestFrame()
    private var received = false

    static func discovery() -> AVCaptureDevice.DiscoverySession {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.continuityCamera], mediaType: .video, position: .unspecified)
    }

    // Session setup, blocking reads and teardown all run on the same worker.
    func open(device: AVCaptureDevice) throws {
        guard device.deviceType == .continuityCamera, device.isConnected else {
            throw ContinuityError.missing
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw ContinuityError.unavailable }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        guard session.canAddOutput(output) else { throw ContinuityError.unavailable }
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        if let video = output.connection(with: .video), video.isVideoMirroringSupported {
            video.automaticallyAdjustsVideoMirroring = false
            video.isVideoMirrored = false
        }
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: {
            $0.minFrameRate <= 30 && $0.maxFrameRate >= 30
        }), (try? device.lockForConfiguration()) != nil {
            defer { device.unlockForConfiguration() }
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
        session.startRunning()
        guard session.isRunning else { throw ContinuityError.unavailable }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if sampleBuffer.imageBuffer != nil { frames.offer(sampleBuffer) }
    }

    func next() throws -> CMSampleBuffer {
        let sample = try frames.take(timeout: received ? 5 : 15)
        received = true
        return sample
    }

    func cancel() { frames.cancel() }

    func close() {
        output.setSampleBufferDelegate(nil, queue: nil)
        if session.isRunning { session.stopRunning() }
    }
}
