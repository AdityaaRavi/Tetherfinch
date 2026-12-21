import AVFoundation
import SwiftUI

final class Monitor: ObservableObject {
    let port: UInt16
    private let defaults = UserDefaults.standard
    private var discovery: AVCaptureDevice.DiscoverySession?
    private var iphone: ContinuityInput?
    private let captureQueue = DispatchQueue(label: "dev.tetherfinch.capture", qos: .userInitiated)
    @Published private(set) var source: CameraSource = .android
    @Published private(set) var phones = [PhoneChoice]()
    @Published private(set) var preferredPhone = ""
    @Published private(set) var permission = AVCaptureDevice.authorizationStatus(for: .video)
    var selectedPhone: PhoneChoice? { PhoneChoice.selected(in: phones, preferred: preferredPhone) }

    init(port: UInt16) {
        self.port = port
        guard port == 0 else { return }
        preferredPhone = defaults.string(forKey: "iphoneID") ?? ""
        if CommandLine.arguments.contains("--iphone")
            || (!testing && defaults.string(forKey: "cameraSource") == CameraSource.iphone.rawValue)
        {
            selectSource(.iphone)
        }
    }

    func selectSource(_ choice: CameraSource) {
        guard !connected, source != choice else { return }
        source = choice
        if !testing { defaults.set(choice.rawValue, forKey: "cameraSource") }
        framing =
            (try? JSONDecoder().decode(Framing.self, from: defaults.data(forKey: choice.layoutKey) ?? Data()))
            ?? Framing()
        state = "Ready"
        blocked = false
        locked = false
        camera = nil
        exposure = 0
        zoom = 1
        if choice == .iphone {
            discovery = ContinuityInput.discovery()
            refreshPhones()
        } else {
            discovery = nil
            phones = []
        }
    }

    func choosePhone(_ id: String) {
        guard !connected, phones.contains(where: { $0.id == id }) else { return }
        preferredPhone = id
        if !testing { defaults.set(id, forKey: "iphoneID") }
        state = "Ready"
    }

    func refreshPhones() {
        guard let discovery else { return }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status != permission { permission = status }
        let available = discovery.devices.filter { $0.isConnected && $0.deviceType == .continuityCamera }
            .map { PhoneChoice(id: $0.uniqueID, name: $0.localizedName) }
        if available != phones {
            phones = available
            if !connected && selectedPhone != nil { state = "Ready" }
        }
    }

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
            if !testing {
                UserDefaults.standard.set(try? JSONEncoder().encode(framing), forKey: source.layoutKey)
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
        if source == .iphone { refreshPhones() }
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
        iphone?.cancel()
        iphone = nil
        link?.stop()
        link = nil
        connected = false
        state = message
        fps = 0
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
    }

    func start(retrying: Bool = false) {
        fallback = retrying
        guard !connected || retrying else { return }
        let highRate =
            source == .android && fast && !retrying && !CommandLine.arguments.contains("--check-virtual")
        generation += 1
        let token = generation
        state = "Connecting…"
        connected = true
        if source == .iphone {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                state = "Waiting for camera access…"
                AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                    DispatchQueue.main.async { self?.openPhone(token: token) }
                }
            } else {
                openPhone(token: token)
            }
            return
        }
        captureQueue.async { [self] in
            do {
                guard DispatchQueue.main.sync(execute: { generation == token }) else { return }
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
                try renderFrames(token: token, highRate: highRate, next: stream.next)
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
                        stop(
                            (error as? USBError)?.localizedDescription ?? "Disconnected • Reopen Tetherfinch")
                    }
                }
            }
        }
    }

    private func openPhone(token: Int) {
        guard generation == token else { return }
        refreshPhones()
        guard permission == .authorized else { return stop(ContinuityError.denied.rawValue) }
        guard let id = selectedPhone?.id,
            let device = discovery?.devices.first(where: { $0.uniqueID == id })
        else {
            return stop(phones.isEmpty ? ContinuityError.missing.rawValue : ContinuityError.choose.rawValue)
        }
        if preferredPhone.isEmpty && !testing {
            preferredPhone = id
            defaults.set(id, forKey: "iphoneID")
        }
        let input = ContinuityInput()
        iphone = input
        state = "Connecting to iPhone…"
        captureQueue.async { [self] in
            guard DispatchQueue.main.sync(execute: { generation == token }) else { return }
            defer { input.close() }
            do {
                try input.open(device: device)
                try renderFrames(token: token, highRate: false) { try input.next() }
            } catch {
                DispatchQueue.main.async { [self] in
                    guard generation == token else { return }
                    stop((error as? ContinuityError)?.rawValue ?? ContinuityError.unavailable.rawValue)
                }
            }
        }
    }

    // Continuity supplies uncompressed samples. Android supplies H.264 packets.
    // Framing, preset edits, preview comparison and publication stay identical.
    private func renderFrames(token: Int, highRate: Bool, next: () throws -> CMSampleBuffer?) throws {
        let pipeline = try PicturePipeline()
        var checked = false
        var total = 0
        var renderTotal = 0.0
        var count = 0
        var start = CACurrentMediaTime()
        while true {
            guard let packet = try next() else { continue }
            let (layout, lighting, comparison, divider) = DispatchQueue.main.sync {
                (framing, studio.enabled ? studio.adjustments : Lighting(), compare, split)
            }
            guard let image = try packet.imageBuffer ?? pipeline.decode(packet) else { continue }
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

    }
}
