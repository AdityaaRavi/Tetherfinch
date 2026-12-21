import AVFoundation
import SwiftUI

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
                    Text(String(format: "Render %.1f ms", model.renderMS)).monospacedDigit().foregroundStyle(
                        .secondary
                    )
                    .help(
                        "Mean frame render time including framing and image corrections. Excludes decoding, comparisons and display."
                    )
                }
                if model.fps > 0 {
                    Text("\(model.inputHeight)p  ·  \(model.fps) fps").monospacedDigit().foregroundStyle(
                        .secondary)
                }
            }
            HStack {
                Text(model.virtualStatus).foregroundStyle(.secondary).lineLimit(1)
                if !model.installed && Bundle.main.bundleIdentifier == "dev.tetherfinch.mac" {
                    Button("Install camera") { model.installer.activate() }
                }
                Spacer()
                if model.installed {
                    Toggle("Start on demand", isOn: $model.automatic)
                        .onChange(of: model.automatic) {
                            if !model.automatic && model.autoStarted { model.stop() }
                            if model.automatic {
                                model.blocked = false
                                model.demandChanged(model.requested)
                            }
                        }
                }
                Toggle("Start on launch", isOn: $model.launchLive)
            }
            if model.port == 0 {
                SourcePicker(model: model)
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 14) {
                    Preview(display: model.layer)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)
                        .overlay {
                            if model.state != "Live" {
                                Label(model.source.rawValue, systemImage: "video.slash").foregroundStyle(
                                    .secondary)
                            }
                        }.overlay { ComparisonOverlay(model: model) }
                        .coordinateSpace(name: "picture")
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    HStack {
                        Picker("Preview", selection: $model.compare) {
                            ForEach(Comparison.allCases, id: \.self) { Text($0.rawValue) }
                        }.pickerStyle(.segmented).frame(width: 288).disabled(!model.studio.enabled)
                        Spacer()
                        Text(
                            model.studio.enabled
                                ? (model.compare == .edited
                                    ? "Edits applied to output" : "Comparison is preview only")
                                : "Image edits bypassed"
                        )
                        .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        Button {
                            model.framing.turn = (model.framing.turn + 1) % 4
                        } label: {
                            Label("\(model.framing.turn*90)°", systemImage: "rotate.right")
                        }.help("Rotate clockwise")
                        Picker("Frame", selection: $model.framing.aspect) {
                            ForEach(Framing.ratios, id: \.self) { Text($0) }
                        }.fixedSize()
                        Picker("Crop", selection: $model.framing.fit) {
                            Text("Fill").tag(false)
                            Text("Fit").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 110)
                        Toggle("Mirror", isOn: $model.framing.mirror)
                        Spacer()
                        Text(model.fast ? "High-speed test" : "1080p · 30 fps").foregroundStyle(.secondary)
                    }
                    HStack {
                        Slider(value: $model.framing.scale, in: 1...4) {
                            Text(model.source == .iphone ? "Digital zoom" : "Crop")
                        }
                        Slider(value: $model.framing.x, in: -1...1) { Text("Pan") }
                        Slider(value: $model.framing.y, in: -1...1) { Text("Tilt") }
                        Button("Recenter") {
                            model.framing.x = 0
                            model.framing.y = 0
                        }
                    }
                    if model.source == .android {
                        Grid(horizontalSpacing: 20, verticalSpacing: 14) {
                            GridRow {
                                Text("Zoom").gridColumnAlignment(.leading)
                                Slider(
                                    value: Binding(
                                        get: { model.zoom },
                                        set: {
                                            model.zoom = $0
                                            model.update()
                                        }), in: model.limits == 1...1 ? 1...2 : model.limits, step: 0.05
                                )
                                .disabled(model.limits == 1...1)
                                Text(String(format: "%.2f×", model.zoom)).gridColumnAlignment(.trailing)
                            }
                            GridRow {
                                Text("Camera EV")
                                Slider(
                                    value: Binding(get: { model.exposure }, set: { model.setCameraEV($0) }),
                                    in: model.steps == 0...0 ? 0...1 : model.steps, step: 1
                                ).disabled(model.locked || model.steps == 0...0)
                                Text(String(format: "%+.1f EV", model.exposure * model.increment))
                            }
                        }.monospacedDigit().disabled(model.state != "Live")
                    } else {
                        HStack {
                            Text("Zoom " + String(format: "%.2f×", model.framing.scale)).monospacedDigit()
                            Divider().frame(height: 14)
                            Text("Adjust brightness with Exposure in the Image panel.")
                                .foregroundStyle(.secondary)
                            Spacer()
                        }.font(.callout)
                    }
                    HStack {
                        if model.source == .android {
                            Toggle("Lock exposure", isOn: $model.locked).disabled(
                                !model.canLock || model.state != "Live")
                            Button("Reset camera") {
                                model.zoom = 1
                                model.locked = false
                                model.setCameraEV(0)
                                model.framing = Framing()
                            }
                        } else {
                            Button("Reset framing") { model.framing = Framing() }
                        }
                        Spacer()
                        Button(model.connected ? "Stop camera" : "Start camera") {
                            if model.connected { model.stop() } else { model.start() }
                        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    }
                }.frame(minWidth: 580, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                StudioPanel(model: model)
            }
        }.padding(20).frame(minWidth: 980, minHeight: 692).tint(.mint).preferredColorScheme(.dark)

            .onChange(of: model.locked) { model.update() }
    }
}

private struct SourcePicker: View {
    @ObservedObject var model: Monitor

    var body: some View {
        HStack(spacing: 12) {
            Picker("Source", selection: Binding(get: { model.source }, set: model.selectSource)) {
                ForEach(CameraSource.allCases, id: \.self) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .frame(width: 265)
            .disabled(model.connected)
            .help(model.connected ? "Stop capture to change sources." : "Choose a camera input.")
            if model.source == .android {
                if model.state != "Live" {
                    Text("Unlock your phone, open Tetherfinch and tap Start USB.")
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer()
                    Button("Connect USB") {
                        do {
                            try DirectUSB.prepare()
                            model.state = "Ready"
                        } catch { model.state = error.localizedDescription }
                    }.disabled(model.connected)
                } else {
                    Spacer()
                }
            } else if model.permission == .denied || model.permission == .restricted {
                Text("Camera access is off.").foregroundStyle(.secondary)
                Spacer()
                Button("Camera settings…") {
                    if let url = URL(
                        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
                    {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                if !model.phones.isEmpty {
                    Picker(
                        "iPhone",
                        selection: Binding(
                            get: { model.selectedPhone?.id ?? "" }, set: model.choosePhone)
                    ) {
                        if model.selectedPhone == nil { Text("Choose iPhone…").tag("") }
                        ForEach(model.phones) { phone in Text(phone.name).tag(phone.id) }
                    }.labelsHidden().frame(maxWidth: 240).disabled(model.connected)
                }
                if model.permission == .notDetermined {
                    Text("Start camera to grant access.").foregroundStyle(.secondary)
                } else if model.phones.isEmpty {
                    Text("Lock your iPhone and place it nearby, or connect it by USB.")
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer()
                Link("Setup guide", destination: URL(string: "https://support.apple.com/en-us/102546")!)
            }
        }.font(.callout)
    }
}
