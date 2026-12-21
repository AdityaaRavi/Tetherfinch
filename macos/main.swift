import AVFoundation
import SwiftUI
import VideoToolbox

signal(SIGPIPE, SIG_IGN)
if CommandLine.arguments.contains("--probe") {
    VirtualCamera().probe()
    exit(0)
}
// The previous release predates the process lock. Avoid opening USB while
// a packaged copy is still running, including when launching a CLI test.
for id in ["dev.tetherfinch.usb", "dev.tetherfinch.mac"] {
    if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .first(where: { $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching })
    {
        fputs("Tetherfinch is already running. Quit it before starting another build.\n", stderr)
        if Bundle.main.bundleIdentifier == id { other.activate(options: []) }
        exit(75)
    }
}
HostLease.acquire()
if CommandLine.arguments.contains("--prepare-usb") {
    do {
        try DirectUSB.prepare()
        print("USB accessory mode requested")
    } catch {
        print(error.localizedDescription)
        exit(1)
    }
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
                try check(
                    VTDecompressionSessionCreate(
                        allocator: nil, formatDescription: stream.format!,
                        decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil,
                        decompressionSessionOut: &decoder))
                print(CMVideoFormatDescriptionGetDimensions(stream.format!))
            }
            try check(
                VTDecompressionSessionDecodeFrame(
                    decoder!, sampleBuffer: sample, flags: [], infoFlagsOut: nil
                ) {
                    status, _, image, _, _ in
                    if status != 0 || image == nil { exit(2) }
                    count += 1
                })
            if count == 1 { start = CACurrentMediaTime() }
            if count == 45 { stream.send("set 1.4 1 0") }
            if count == 90 { stream.send("set 1 0 1") }
            if count == 120 { stream.send("set 1 0 0") }
        }
        print("Decoded", count, "frames, FPS", Double(count - 1) / (CACurrentMediaTime() - start))
        stream.stop()
    } catch {
        print(error)
        exit(1)
    }
    exit(0)
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
let model = Monitor(port: port)
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1140, height: 790),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
window.title = "Tetherfinch"
window.isReleasedWhenClosed = false
window.contentView = NSHostingView(rootView: DeskView(model: model))
window.contentMinSize = NSSize(width: 980, height: 692)
if let visible = NSScreen.main?.visibleFrame {
    window.setFrame(
        NSRect(
            origin: visible.origin,
            size: NSSize(
                width: min(window.frame.width, visible.width),
                height: min(window.frame.height, visible.height))), display: false)
}
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
if CommandLine.arguments.contains("--check-preview") {
    func cycle(_ remaining: Int) {
        model.studio.adjustments = Lighting.examples[remaining - 1].1
        model.studio.enabled = true
        model.compare = remaining == 1 ? .split : .edited
        model.framing.turn = remaining
        model.framing.aspect = remaining == 1 ? "9:16" : "4:3"
        model.measured = []
        model.demandChanged(true)
        model.demandChanged(true)
        DispatchQueue.main.asyncAfter(
            deadline: .now()
                + (CommandLine.arguments.contains("--sustain")
                    ? 32 : (CommandLine.arguments.contains("--allow-fallback") ? 14 : 7))
        ) {
            let renderer = model.layer.sampleBufferRenderer
            if #available(macOS 14.4, *) {
                let output = levels(renderer.displayedPixelBuffer())
                print("Displayed", output, "render ms", model.renderMS)
                guard output.visible && model.layer.superlayer != nil else {
                    print("Missing or blank preview")
                    exit(7)
                }
            }
            print("Preview", model.state, model.measured, renderer.status.rawValue)
            let rates = model.measured.dropFirst()
            let mean = Double(rates.reduce(0, +)) / Double(max(1, rates.count))
            print("Average after warmup", mean, "height", model.inputHeight, "fallback", model.fallback)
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
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            ticks += 1
            if #available(macOS 14.4, *), model.fps > 0 {
                let stats = levels(model.layer.sampleBufferRenderer.displayedPixelBuffer())
                print("Sent", stats)
                hadImage = hadImage || stats.visible
            }
            print(ticks, model.virtualStatus, model.state, model.fps, "visible", hadImage)
            if hadImage, model.connected, let index = CommandLine.arguments.firstIndex(of: "--stop-marker"),
                index + 1 < CommandLine.arguments.count,
                FileManager.default.fileExists(atPath: CommandLine.arguments[index + 1])
            {
                print("Simulating Stop camera")
                model.stop()
            }
            if hadImage && !model.connected && !model.requested {
                idleTicks += 1
                if idleTicks == 1 { print("Source client released, camera idle") }
                if idleTicks >= 8 { exit(0) }
            }
            if ticks >= 40 {
                model.stop()
                exit(8)
            }
        }
    }
    model.installer.status = { model.virtualStatus = $0 }
    if model.source == .android && port == 0 && Bundle.main.bundleIdentifier == "dev.tetherfinch.usb" {
        do { try DirectUSB.prepare() } catch { model.state = error.localizedDescription }
    }
    model.poll()
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in model.poll() }
    if !CommandLine.arguments.contains("--idle") && !CommandLine.arguments.contains("--check-virtual")
        && !model.connected && (model.launchLive || CommandLine.arguments.contains("--start"))
    {
        model.start()
    }
}
app.run()
