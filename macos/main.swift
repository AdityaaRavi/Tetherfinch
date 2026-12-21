import AppKit
import VideoToolbox
import AVFoundation

signal(SIGPIPE, SIG_IGN)
if CommandLine.arguments.contains("--probe") {
    VirtualCamera().probe()
    exit(0)
}
// The previous release predates the process lock. Avoid opening USB while
// a packaged copy is still running, including when launching a CLI test.
for id in ["dev.tetherfinch.usb","dev.tetherfinch.mac"] {
    if let other = NSRunningApplication.runningApplications(withBundleIdentifier:id)
        .first(where:{ $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching }) {
        fputs("Tetherfinch is already running. Quit it before starting another build.\n",stderr)
        if Bundle.main.bundleIdentifier == id { other.activate(options:[]) }
        exit(75)
    }
}
HostLease.acquire()
if CommandLine.arguments.contains("--prepare-usb") {
    do { try DirectUSB.prepare(); print("USB accessory mode requested") }
    catch { print(error.localizedDescription); exit(1) }
    exit(0)
}
let port = CommandLine.arguments.dropFirst().first.flatMap { UInt16($0) } ?? 0
if CommandLine.arguments.contains("--test") {
    do {
        let stream = try Receiver(port: port)
        print(try stream.hello())
        stream.send(CommandLine.arguments.contains("--60") ? "start 60" : "start")
        var decoder: VTDecompressionSession?
        var count = 0
        var start = 0.0
        while count < 151 {
            guard let sample = try stream.next() else { continue }
            if decoder == nil {
                try check(VTDecompressionSessionCreate(allocator: nil, formatDescription: stream.format!,
                    decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &decoder))
                print(CMVideoFormatDescriptionGetDimensions(stream.format!))
            }
            try check(VTDecompressionSessionDecodeFrame(decoder!, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
                status, _, image, _, _ in
                if status != 0 || image == nil { exit(2) }
                count += 1
            })
            if count == 1 { start = CACurrentMediaTime() }
            if count == 45 { stream.send("set 1.4 1 0") }
            if count == 90 { stream.send("set 1 0 1") }
            if count == 120 { stream.send("set 1 0 0") }
        }
        print("Decoded",count,"frames, FPS",Double(count-1)/(CACurrentMediaTime()-start))
        stream.stop()
    } catch { print(error); exit(1) }
    exit(0)
}

import SwiftUI
final class Monitor: ObservableObject {
    @Published var studio = Studio.restore() {
        didSet { if !testing { studio.persist() } }
    }
    private let testing = CommandLine.arguments.contains { $0.hasPrefix("--check-") }
    @Published var compare:Comparison = .edited
    @Published var split = 0.5
    @Published var renderMS = 0.0
    var previewWidth:CGFloat = 1
    var lookName:String {
        if studio.adjustments == Lighting() { return "Neutral" }
        return Lighting.examples.first { $0.1 == studio.adjustments }?.0 ?? "Custom"
    }
    func resetImage() {
        studio.adjustments = Lighting()
        studio.selected = nil
        studio.enabled = true
        compare = .edited
    }
    func apply(_ item:LightingPreset) {
        studio.load(item)
        compare = .edited
        locked = false
        exposure = min(steps.upperBound,max(steps.lowerBound,(item.cameraEV/max(increment,0.001)).rounded()))
        update()
    }
    func setCameraEV(_ value:Double) {
        exposure = value
        studio.cameraEV = value*increment
        update()
    }
    @Published var framing = (try? JSONDecoder().decode(Framing.self,from:UserDefaults.standard.data(forKey:"layout") ?? Data())) ?? Framing() {
        didSet {
            if !CommandLine.arguments.contains("--check-preview") {
                UserDefaults.standard.set(try? JSONEncoder().encode(framing),forKey:"layout")
            }
        }
    }
    // Keep constrained capture behind an explicit diagnostic flag until verified on Samsung.
    let fast = CommandLine.arguments.contains("--60")
    let virtual = VirtualCamera()
    let installer = Installer()
    @Published var virtualStatus = "Checking camera extension…"
    @Published var installed = false
    @Published var launchLive = UserDefaults.standard.bool(forKey:"launchLive") {
        didSet { UserDefaults.standard.set(launchLive,forKey:"launchLive") }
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
        let label = live == nil ? "Camera extension unavailable" : name + (live == true ? (virtual.obs && connected ? " • Stop manually" : " • active") : " • ready")
        if virtualStatus != label && (live != nil || virtualStatus == "Checking camera extension…" || virtualStatus.contains("Camera")) {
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
    var limits = 1.0...8.0
    var steps = -20.0...20.0
    var increment = 0.1
    var canLock = true
    var link: Receiver?
    var generation = 0
    let layer = AVSampleBufferDisplayLayer()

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
                DispatchQueue.main.sync {
                    guard generation == token else { return stream.stop() }
                    link = stream
                    if port == 0 { state = "Waiting for USB…" }
                }
                stream.controls = { [weak self] fields in
                    guard let low = Double(fields[1]),let high = Double(fields[2]),low <= high,
                          let minEV = Double(fields[3]),let maxEV = Double(fields[4]),minEV <= maxEV,
                          let step = Double(fields[5]),let value = Double(fields[7]),
                          (low...high).contains(value) else { return }
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        self.limits = low...high
                        self.steps = minEV...maxEV
                        self.increment = step
                        self.canLock = fields[6] == "true"
                        self.zoom = value
                        self.exposure = min(max(self.exposure,minEV),maxEV)
                    }
                }
                let info = try stream.hello()
                guard let low = Double(info[1]), let high = Double(info[2]), low <= 1, high >= 1,
                      let minEV = Double(info[3]), let maxEV = Double(info[4]), minEV <= 0, maxEV >= 0,
                      let step = Double(info[5]) else { throw Failure.malformed }
                DispatchQueue.main.sync {
                    guard generation == token else { return stream.stop() }
                    limits = low...high
                    steps = minEV...maxEV
                    increment = step
                    canLock = info[6] == "true"
                    link = stream
                    exposure = min(maxEV,max(minEV,(studio.cameraEV/max(step,0.001)).rounded()))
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
                    let (layout,lighting,comparison,divider) = DispatchQueue.main.sync {
                        (framing,studio.enabled ? studio.adjustments : Lighting(),compare,split)
                    }
                    guard let image = try pipeline.decode(packet) else { continue }
                    guard let sample = try autoreleasepool(invoking: {
                        try pipeline.render(image,packet.presentationTimeStamp,layout,lighting)
                    }) else { continue }
                    renderTotal += pipeline.renderMS
                    // Comparison affects only the local monitor. Always publish the clean output.
                    var preview = sample
                    if comparison != .edited && lighting != Lighting() {
                        preview = try autoreleasepool {
                            try pipeline.render(image,packet.presentationTimeStamp,layout,
                                comparison == .original ? Lighting() : lighting,
                                split:comparison == .split ? divider : nil)
                        } ?? sample
                    }
                    total += 1
                    if highRate && !checked && total % 15 == 0 {
                        checked = levels(sample.imageBuffer).visible
                        if !checked && total >= 90 { throw Failure.malformed }
                    }
                    let attachments = CMSampleBufferGetSampleAttachmentsArray(preview, createIfNecessary: true)! as NSArray
                    (attachments[0] as? NSMutableDictionary)?[kCMSampleAttachmentKey_DisplayImmediately] = true
                    count += 1
                    let elapsed = CACurrentMediaTime() - start
                    try DispatchQueue.main.sync {
                        guard generation == token else { throw Failure.disconnected }
                        let renderer = layer.sampleBufferRenderer
                        if let height = packet.formatDescription?.dimensions.height, inputHeight != Int(height) {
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
                            renderMS = renderTotal/Double(count)
                            renderTotal = 0
                            fps = Int((Double(count)/elapsed).rounded())
                            if CommandLine.arguments.contains("--check-preview") { measured.append(fps) }
                            count = 0
                            start = CACurrentMediaTime()
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { [self] in
                    guard generation == token else { return }
                    if highRate && (!CommandLine.arguments.contains("--check-preview") || CommandLine.arguments.contains("--allow-fallback")) {
                        let wasAutomatic = autoStarted
                        stop("Retrying at 30 fps…")
                        blocked = false
                        autoStarted = wasAutomatic
                        connected = true
                        let retryToken = generation
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { [self] in
                            if retryToken == generation { start(retrying:true) }
                        }
                    } else {
                        stop((error as? USBError)?.localizedDescription ?? "Disconnected • Reopen Tetherfinch")
                    }
                }
            }
        }
    }
}

struct Preview: NSViewRepresentable {
    let display: AVSampleBufferDisplayLayer
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = display
        view.wantsLayer = true
        display.videoGravity = .resizeAspect
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct DeskView: View {
    @ObservedObject var model: Monitor
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 31, height: 31)
                Text("Tetherfinch").font(.title2.bold())
                Spacer()
                Circle().fill(model.state == "Live" ? Color.mint : .gray).frame(width: 8)
                Text(model.state)
                if model.fallback { Text("60 fps unavailable • using 30").foregroundStyle(.orange) }
                if model.fps > 0 {
                    Text(String(format:"Render %.1f ms",model.renderMS)).monospacedDigit().foregroundStyle(.secondary)
                        .help("Mean frame render time including framing and image corrections. Excludes decoding, comparisons and display.")
                }
                if model.fps > 0 { Text("\(model.inputHeight)p  ·  \(model.fps) fps").monospacedDigit().foregroundStyle(.secondary) }
            }
            HStack {
                Text(model.virtualStatus).foregroundStyle(.secondary).lineLimit(1)
                if !model.installed && Bundle.main.bundleIdentifier == "dev.tetherfinch.mac" {
                    Button("Install camera") { model.installer.activate() }
                }
                Spacer()
                if model.installed {
                    Toggle("Start on demand",isOn:$model.automatic)
                        .onChange(of:model.automatic) {
                            if !model.automatic && model.autoStarted { model.stop() }
                            if model.automatic { model.blocked = false; model.demandChanged(model.requested) }
                        }
                }
                Toggle("Start on launch",isOn:$model.launchLive)
            }
            if port == 0 && model.state != "Live" {
                HStack {
                    Text("USB • Unlock your phone, open Tetherfinch and tap Start USB.")
                    Spacer()
                    Button("Connect USB") {
                        do { try DirectUSB.prepare(); model.state = "Ready" }
                        catch { model.state = error.localizedDescription }
                    }.disabled(model.connected)
                }.font(.callout)
            }
            HStack(alignment:.top,spacing:20) {
            VStack(spacing:14) {
            Preview(display: model.layer)
                .aspectRatio(16/9, contentMode: .fit)
                .background(Color.black)
                .overlay {
                    if model.state != "Live" {
                        Label("USB  /  Rear camera", systemImage: "video.slash").foregroundStyle(.secondary)
                    }
                }.overlay { ComparisonOverlay(model:model) }
                .coordinateSpace(name:"picture")
                .clipShape(RoundedRectangle(cornerRadius: 14))
            HStack {
                Picker("Preview",selection:$model.compare) {
                    ForEach(Comparison.allCases,id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.segmented).frame(width:288).disabled(!model.studio.enabled)
                Spacer()
                Text(model.studio.enabled ? (model.compare == .edited ? "Edits applied to output" : "Comparison is preview only") : "Image edits bypassed")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button { model.framing.turn = (model.framing.turn+1)%4 } label: {
                    Label("\(model.framing.turn*90)°", systemImage:"rotate.right")
                }.help("Rotate clockwise")
                Picker("Frame",selection:$model.framing.aspect) {
                    ForEach(Framing.ratios,id: \.self) { Text($0) }
                }.fixedSize()
                Picker("Crop",selection:$model.framing.fit) {
                    Text("Fill").tag(false)
                    Text("Fit").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:110)
                Toggle("Mirror",isOn:$model.framing.mirror)
                Spacer()
                Text(model.fast ? "High-speed test" : "1080p · 30 fps").foregroundStyle(.secondary)
            }
            HStack {
                Slider(value:$model.framing.scale,in:1...4) { Text("Crop") }
                Slider(value:$model.framing.x,in:-1...1) { Text("Pan") }
                Slider(value:$model.framing.y,in:-1...1) { Text("Tilt") }
                Button("Recenter") { model.framing.x = 0; model.framing.y = 0 }
            }
            Grid(horizontalSpacing: 20, verticalSpacing: 14) {
                GridRow {
                    Text("Zoom").gridColumnAlignment(.leading)
                    Slider(value: Binding(get: { model.zoom },set: { model.zoom = $0; model.update() }), in: model.limits, step: 0.05)
                    Text(String(format: "%.2f×", model.zoom)).gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text("Camera EV")
                    Slider(value: Binding(get:{ model.exposure },set:{ model.setCameraEV($0) }), in: model.steps, step: 1).disabled(model.locked)
                    Text(String(format: "%+.1f EV", model.exposure * model.increment))
                }
            }.monospacedDigit().disabled(model.state != "Live")
            HStack {
                Toggle("Lock exposure", isOn: $model.locked).disabled(!model.canLock || model.state != "Live")
                Button("Reset camera") { model.zoom = 1; model.locked = false; model.setCameraEV(0); model.framing = Framing() }
                Spacer()
                Button(model.connected ? "Stop camera" : "Start camera") {
                    if model.connected { model.stop() } else { model.start() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            }.frame(minWidth:580,maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            StudioPanel(model:model)
            }
        }.padding(20).frame(minWidth:980,minHeight:692).tint(.mint).preferredColorScheme(.dark)


            .onChange(of: model.locked) { model.update() }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
let model = Monitor()
let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1140,height: 790),
                      styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
window.title = "Tetherfinch"
window.isReleasedWhenClosed = false
window.contentView = NSHostingView(rootView: DeskView(model: model))
window.contentMinSize = NSSize(width:980,height:692)
if let visible = NSScreen.main?.visibleFrame {
    window.setFrame(NSRect(origin:visible.origin,size:NSSize(width:min(window.frame.width,visible.width),height:min(window.frame.height,visible.height))),display:false)
}
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
if CommandLine.arguments.contains("--check-preview") {
    func cycle(_ remaining: Int) {
        model.studio.adjustments = Lighting.examples[remaining-1].1
        model.studio.enabled = true
        model.compare = remaining == 1 ? .split : .edited
        model.framing.turn = remaining
        model.framing.aspect = remaining == 1 ? "9:16" : "4:3"
        model.measured = []
        model.demandChanged(true)
        model.demandChanged(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + (CommandLine.arguments.contains("--sustain") ? 32 : (CommandLine.arguments.contains("--allow-fallback") ? 14 : 7))) {
            let renderer = model.layer.sampleBufferRenderer
            if #available(macOS 14.4, *) {
                let output = levels(renderer.displayedPixelBuffer())
                print("Displayed",output,"render ms",model.renderMS)
                guard output.visible && model.layer.superlayer != nil else { print("Missing or blank preview"); exit(7) }
            }
            print("Preview", model.state, model.measured, renderer.status.rawValue)
            let rates = model.measured.dropFirst()
            let mean = Double(rates.reduce(0,+))/Double(max(1,rates.count))
            print("Average after warmup",mean,"height",model.inputHeight,"fallback",model.fallback)
            guard mean >= (model.fast && !model.fallback ? 54 : 27) else { exit(5) }
            guard model.fps > 0, renderer.status == .rendering else { exit(3) }
            if remaining == 1 {
                model.stop()
                model.demandChanged(true)
                guard !model.connected else { exit(6) }
            }
            model.demandChanged(false)
            guard !model.connected else { exit(4) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if remaining == 1 { exit(0) }
                cycle(remaining - 1)
            }
        }
    }
    cycle(2)
} else {
    if CommandLine.arguments.contains("--check-virtual") {
        model.studio.adjustments = Lighting.examples[1].1
        model.studio.enabled = true
        var hadImage = false
        var ticks = 0
        var idleTicks = 0
        Timer.scheduledTimer(withTimeInterval:1,repeats:true) { timer in
            ticks += 1
            if #available(macOS 14.4, *), model.fps > 0 {
                let stats = levels(model.layer.sampleBufferRenderer.displayedPixelBuffer())
                print("Sent",stats)
                hadImage = hadImage || stats.visible
            }
            print(ticks,model.virtualStatus,model.state,model.fps,"visible",hadImage)
            if hadImage, model.connected, let index = CommandLine.arguments.firstIndex(of:"--stop-marker"),
               index+1 < CommandLine.arguments.count,
               FileManager.default.fileExists(atPath:CommandLine.arguments[index+1]) {
                print("Simulating Stop camera")
                model.stop()
            }
            if hadImage && !model.connected && !model.requested {
                idleTicks += 1
                if idleTicks == 1 { print("Source client released, camera idle") }
                if idleTicks >= 8 { exit(0) }
            }
            if ticks >= 40 { model.stop(); exit(8) }
        }
    }
    model.installer.status = { model.virtualStatus = $0 }
    if port == 0 && Bundle.main.bundleIdentifier == "dev.tetherfinch.usb" {
        do { try DirectUSB.prepare() }
        catch { model.state = error.localizedDescription }
    }
    model.poll()
    Timer.scheduledTimer(withTimeInterval:0.5,repeats:true) { _ in model.poll() }
    if !CommandLine.arguments.contains("--idle") && !CommandLine.arguments.contains("--check-virtual") && !model.connected && (model.launchLive || CommandLine.arguments.contains("--start")) { model.start() }
}
app.run()
