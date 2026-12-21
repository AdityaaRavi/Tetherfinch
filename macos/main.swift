import AppKit
import VideoToolbox
import AVFoundation

signal(SIGPIPE, SIG_IGN)
guard CommandLine.arguments.count >= 2, let parsedPort = UInt16(CommandLine.arguments[1]) else {
    print("Use ./run.sh to connect the USB device")
    exit(1)
}
let port = parsedPort
if CommandLine.arguments.contains("--test") {
    do {
        let stream = try Receiver(port: port)
        print(try stream.hello())
        stream.send("start")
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
    @Published var state = "Ready"
    @Published var zoom = 1.0
    @Published var exposure = 0.0
    @Published var locked = false
    @Published var connected = false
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
        generation += 1
        link?.stop()
        link = nil
        connected = false
        state = message
        fps = 0
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
    }

    func start() {
        generation += 1
        let token = generation
        state = "Connecting…"
        connected = true
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                let stream = try Receiver(port: port)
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
                    update()
                    stream.send("start")
                }
                var count = 0
                var start = CACurrentMediaTime()
                while true {
                    guard let sample = try stream.next() else { continue }
                    let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)! as NSArray
                    (attachments[0] as? NSMutableDictionary)?[kCMSampleAttachmentKey_DisplayImmediately] = true
                    count += 1
                    let elapsed = CACurrentMediaTime() - start
                    try DispatchQueue.main.sync {
                        guard generation == token else { throw Failure.disconnected }
                        let renderer = layer.sampleBufferRenderer
                        if renderer.status == .failed { throw Failure.malformed }
                        renderer.enqueue(sample)
                        if state != "Live" { state = "Live" }
                        if elapsed >= 1 {
                            fps = Int((Double(count)/elapsed).rounded())
                            count = 0
                            start = CACurrentMediaTime()
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { [self] in
                    if generation == token { stop("Disconnected • Reopen LensBridge") }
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
        VStack(spacing: 18) {
            HStack {
                Image(systemName: "camera.aperture").font(.title).foregroundStyle(.mint)
                Text("LensBridge").font(.title2.bold())
                Spacer()
                Circle().fill(model.state == "Live" ? Color.mint : .gray).frame(width: 8)
                Text(model.state)
                if model.fps > 0 { Text("1080p  ·  \(model.fps) fps").monospacedDigit().foregroundStyle(.secondary) }
            }
            Preview(display: model.layer)
                .aspectRatio(16/9, contentMode: .fit)
                .background(Color.black)
                .overlay {
                    if model.state != "Live" {
                        Label("USB  /  Rear camera", systemImage: "video.slash").foregroundStyle(.secondary)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 14))
            Grid(horizontalSpacing: 20, verticalSpacing: 14) {
                GridRow {
                    Text("Zoom").gridColumnAlignment(.leading)
                    Slider(value: $model.zoom, in: model.limits, step: 0.05)
                    Text(String(format: "%.2f×", model.zoom)).gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text("Exposure")
                    Slider(value: $model.exposure, in: model.steps, step: 1).disabled(model.locked)
                    Text(String(format: "%+.1f EV", model.exposure * model.increment))
                }
            }.monospacedDigit().disabled(model.state != "Live")
            HStack {
                Toggle("Lock exposure", isOn: $model.locked).disabled(!model.canLock || model.state != "Live")
                Button("Reset") { model.zoom = 1; model.exposure = 0; model.locked = false }
                Spacer()
                Button(model.connected ? "Stop camera" : "Start camera") {
                    if model.connected { model.stop() } else { model.start() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.padding(24).tint(.mint).preferredColorScheme(.dark)
            .onChange(of: model.zoom) { model.update() }
            .onChange(of: model.exposure) { model.update() }
            .onChange(of: model.locked) { model.update() }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
let model = Monitor()
let window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 800,height: 650),
                      styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
window.title = "LensBridge"
window.isReleasedWhenClosed = false
window.contentView = NSHostingView(rootView: DeskView(model: model))
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
if CommandLine.arguments.contains("--check-preview") {
    func cycle(_ remaining: Int) {
        model.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            let renderer = model.layer.sampleBufferRenderer
            print("Preview", model.state, model.fps, renderer.status.rawValue)
            guard model.fps > 0, renderer.status == .rendering else { exit(3) }
            model.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if remaining == 1 { exit(0) }
                cycle(remaining - 1)
            }
        }
    }
    cycle(2)
}
app.run()
