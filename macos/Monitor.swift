import AVFoundation
import SwiftUI

final class Monitor: ObservableObject {
    let port: UInt16
    init(port: UInt16) { self.port = port }

    @Published var studio = Studio.restore() {
        didSet { if !testing { studio.persist() } }
    }
    private let testing = CommandLine.arguments.contains { $0.hasPrefix("--check-") }
    @Published var compare: Comparison = .edited
    @Published var split = 0.5
    @Published var renderMS = 0.0
    var previewWidth: CGFloat = 1
    var lookName: String {
        if studio.adjustments == Lighting() { return "Neutral" }
        return Lighting.examples.first { $0.1 == studio.adjustments }?.0 ?? "Custom"
    }
    func resetImage() {
        studio.adjustments = Lighting()
        studio.selected = nil
        studio.enabled = true
        compare = .edited
    }
    func apply(_ item: LightingPreset) {
        studio.load(item)
        compare = .edited
        locked = false
        exposure = camera?.exposureIndex(for: item.cameraEV) ?? 0
        update()
    }
    func setCameraEV(_ value: Double) {
        exposure = value
        studio.cameraEV = value * increment
        update()
    }
    @Published var framing =
        (try? JSONDecoder().decode(Framing.self, from: UserDefaults.standard.data(forKey: "layout") ?? Data()))
        ?? Framing()
    {
        didSet {
            if !CommandLine.arguments.contains("--check-preview") {
                UserDefaults.standard.set(try? JSONEncoder().encode(framing), forKey: "layout")
            }
        }
    }
    // Keep constrained capture behind an explicit diagnostic flag until verified on Samsung.
    let fast = CommandLine.arguments.contains("--60")
    let virtual = VirtualCamera()
    let installer = Installer()
    @Published var virtualStatus = "Checking camera extension…"
    @Published var installed = false
    @Published var launchLive = UserDefaults.standard.bool(forKey: "launchLive") {
        didSet { UserDefaults.standard.set(launchLive, forKey: "launchLive") }
    }
    @Published var automatic = true
    @Published var fallback = false
    var measured = [Int]()
    var requested = false
    var autoStarted = false
    var blocked = false

    func demandChanged(_ live: Bool) {
        requested = live
        if !live {
            blocked = false
            virtual.close()
            if autoStarted { stop() }
        } else if automatic && !connected && !blocked {
            autoStarted = true
            start()
        }
    }
    func poll() {
        let live = virtual.demand()
        if installed != (live != nil) { installed = live != nil }
        let name = virtual.obs ? "OBS Virtual Camera" : "Tetherfinch Camera"
        let label =
            live == nil
            ? "Camera extension unavailable"
            : name
                + (live == true ? (virtual.obs && connected ? " • Stop manually" : " • active") : " • ready")
        if virtualStatus != label
            && (live != nil || virtualStatus == "Checking camera extension…"
                || virtualStatus.contains("Camera"))
        {
            virtualStatus = label
        }
        if (live == true) != requested { demandChanged(live == true) }
    }
    @Published var state = "Ready"
    @Published var zoom = 1.0
    @Published var exposure = 0.0
    @Published var locked = false
    @Published var connected = false
    @Published var inputHeight = 0
    @Published var fps = 0
    private var camera: CameraControls?
    var limits: ClosedRange<Double> { camera?.zoomRange ?? 1...1 }
    var steps: ClosedRange<Double> { camera?.exposureRange ?? 0...0 }
    var increment: Double { camera?.exposureStep ?? 0 }
    var canLock: Bool { camera?.supportsLock ?? false }
    var link: Receiver?
    var generation = 0
    let layer = AVSampleBufferDisplayLayer()

    private func configure(_ controls: CameraControls) {
        camera = controls
        if !canLock { locked = false }
        zoom = controls.zoom
        exposure = controls.exposureIndex(for: studio.cameraEV)
    }

    func update() {
        link?.send("set \(zoom) \(Int(exposure)) \(locked ? 1 : 0)")
    }

    func stop(_ message: String = "Ready") {
        blocked = requested
        autoStarted = false
        virtual.close()
        generation += 1
        link?.stop()
        link = nil
        connected = false
        state = message
        fps = 0
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
    }

    func start(retrying: Bool = false) {
        fallback = retrying
        let highRate = fast && !retrying && !CommandLine.arguments.contains("--check-virtual")
        generation += 1
        let token = generation
        state = "Connecting…"
        connected = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                let stream = try Receiver(port: port)
                try DispatchQueue.main.sync {
                    guard generation == token else { throw Failure.disconnected }
                    link = stream
                    if port == 0 { state = "Waiting for USB…" }
                }
                stream.controls = { [weak self] report in
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        let previousIndex = self.exposure
                        let wasLocked = self.locked
                        self.configure(report)
                        // A lens change can change the EV step or lock capability.
                        if previousIndex != self.exposure || wasLocked != self.locked {
                            self.update()
                        }
                    }
                }
                let info = try stream.hello()
                try DispatchQueue.main.sync {
                    guard generation == token else { throw Failure.disconnected }
                    configure(info)
                    stream.send("sync \(Int(exposure)) \(locked ? 1 : 0)")
                    stream.send(highRate ? "start 60" : "start")
                }
                let pipeline = try PicturePipeline()
                var checked = false
                var total = 0
                var renderTotal = 0.0
                var count = 0
                var start = CACurrentMediaTime()
                while true {
                    guard let packet = try stream.next() else { continue }
                    let (layout, lighting, comparison, divider) = DispatchQueue.main.sync {
                        (framing, studio.enabled ? studio.adjustments : Lighting(), compare, split)
                    }
                    guard let image = try pipeline.decode(packet) else { continue }
                    guard
                        let sample = try autoreleasepool(invoking: {
                            try pipeline.render(image, packet.presentationTimeStamp, layout, lighting)
                        })
                    else { continue }
                    renderTotal += pipeline.renderMS
                    // Comparison affects only the local monitor. Always publish the clean output.
                    var preview = sample
                    if comparison != .edited && lighting != Lighting() {
                        preview =
                            try autoreleasepool {
                                try pipeline.render(
                                    image, packet.presentationTimeStamp, layout,
                                    comparison == .original ? Lighting() : lighting,
                                    split: comparison == .split ? divider : nil)
                            } ?? sample
                    }
                    total += 1
                    if highRate && !checked && total % 15 == 0 {
                        checked = levels(sample.imageBuffer).visible
                        if !checked && total >= 90 { throw Failure.malformed }
                    }
                    let attachments =
                        CMSampleBufferGetSampleAttachmentsArray(preview, createIfNecessary: true)! as NSArray
                    (attachments[0] as? NSMutableDictionary)?[kCMSampleAttachmentKey_DisplayImmediately] =
                        true
                    count += 1
                    let elapsed = CACurrentMediaTime() - start
                    try DispatchQueue.main.sync {
                        guard generation == token else { throw Failure.disconnected }
                        let renderer = layer.sampleBufferRenderer
                        if let height = packet.formatDescription?.dimensions.height,
                            inputHeight != Int(height)
                        {
                            inputHeight = Int(height)
                        }
                        if renderer.status == .failed { throw Failure.malformed }
                        if renderer.isReadyForMoreMediaData { renderer.enqueue(preview) }
                        if installed && (requested || virtual.obs) && !virtual.publish(sample) {
                            virtualStatus = "Video feed failed"
                            throw Failure.disconnected
                        }
                        if (!highRate || checked) && state != "Live" { state = "Live" }
                        if elapsed >= 1 {
                            renderMS = renderTotal / Double(count)
                            renderTotal = 0
                            fps = Int((Double(count) / elapsed).rounded())
                            if CommandLine.arguments.contains("--check-preview") { measured.append(fps) }
                            count = 0
                            start = CACurrentMediaTime()
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { [self] in
                    guard generation == token else { return }
                    if highRate
                        && (!CommandLine.arguments.contains("--check-preview")
                            || CommandLine.arguments.contains("--allow-fallback"))
                    {
                        let wasAutomatic = autoStarted
                        stop("Retrying at 30 fps…")
                        blocked = false
                        autoStarted = wasAutomatic
                        connected = true
                        let retryToken = generation
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                            if retryToken == generation { start(retrying: true) }
                        }
                    } else {
                        stop((error as? USBError)?.localizedDescription ?? "Disconnected • Reopen Tetherfinch")
                    }
                }
            }
        }
    }
}
