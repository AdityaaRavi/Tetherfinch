import SwiftUI

enum Comparison: String, CaseIterable {
    case edited = "Edited"
    case split = "Split"
    case original = "Original"
}

private struct Dial: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = -100...100
    var ev = false
    init(
        _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double> = -100...100, ev: Bool = false
    ) {
        self.title = title
        _value = value
        self.range = range
        self.ev = ev
    }
    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 76, alignment: .leading)
            Slider(value: $value, in: range, step: ev ? 0.05 : 1).accessibilityLabel(title)
            Button {
                value = 0
            } label: {
                Text(String(format: ev ? "%+.2f" : "%+.0f", value))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(abs(value) > 0.001 ? Color.mint : Color.secondary)
                    .frame(width: 47, alignment: .trailing)
            }.buttonStyle(.plain).help("Reset " + title.lowercased())
        }.frame(height: 23)
    }
}

struct StudioPanel: View {
    @ObservedObject var model: Monitor
    @State private var naming = false
    @State private var deleting = false
    @State private var name = ""
    @State private var renaming = false
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool {
        !clean.isEmpty && clean.count <= 40
            && !model.studio.library.contains {
                (!renaming || $0.id != model.studio.selected)
                    && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame
            }
    }
    private func title(_ label: String, _ symbol: String) -> some View {
        Label(label, systemImage: symbol).font(.headline).foregroundStyle(.primary)
            .padding(.top, 4).padding(.bottom, 2)
    }
    private var selector: some View {
        HStack {
            Menu {
                if !model.studio.library.isEmpty {
                    Section("Saved on this Mac") {
                        ForEach(model.studio.library) { item in
                            Button(item.name) { model.apply(item) }
                        }
                    }
                }
                Section("Starting points") {
                    ForEach(Lighting.examples.indices, id: \.self) { i in
                        Button(Lighting.examples[i].0) {
                            model.studio.selected = nil
                            model.studio.enabled = true
                            model.studio.adjustments = Lighting.examples[i].1
                            model.compare = .edited
                        }
                    }
                    Button("Neutral") { model.resetImage() }
                }
            } label: {
                Text((model.studio.selection?.name ?? model.lookName) + (model.studio.dirty ? " •" : ""))
                    .lineLimit(1)
            }
            Button("Save as…") {
                name = ""
                renaming = false
                naming = true
            }
            Menu {
                Button("Update saved preset") {
                    if let item = model.studio.selection { model.studio.save(item.name, replacing: item.id) }
                }.disabled(!model.studio.dirty)
                Button("Rename…") {
                    name = model.studio.selection?.name ?? ""
                    renaming = true
                    naming = true
                }
                Button("Delete…", role: .destructive) { deleting = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton).fixedSize().disabled(model.studio.selection == nil)
        }
        .sheet(isPresented: $naming) {
            VStack(alignment: .leading, spacing: 16) {
                Text(renaming ? "Rename preset" : "Save lighting preset").font(.title2.bold())
                TextField("e.g. Evening • desk lamp", text: $name).textFieldStyle(.roundedBorder)
                Text(
                    valid || clean.isEmpty
                        ? "Includes image adjustments and phone exposure compensation. Framing stays separate."
                        : "Choose a unique name up to 40 characters."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { naming = false }.keyboardShortcut(.cancelAction)
                    Button("Save") {
                        if renaming,
                            let i = model.studio.library.firstIndex(where: { $0.id == model.studio.selected })
                        {
                            model.studio.library[i].name = clean
                        } else {
                            model.studio.save(clean)
                        }
                        naming = false
                    }.disabled(!valid).keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 370)
        }
        .alert("Delete this preset?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { model.studio.deleteSelected() }
        } message: {
            Text("Your current image settings will stay in place.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Image").font(.title2.bold())
                Spacer()
                Toggle("Apply to output", isOn: $model.studio.enabled)
                    .toggleStyle(.switch).controlSize(.small)
                    .onChange(of: model.studio.enabled) { model.compare = .edited }
            }
            selector
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    title("Light", "sun.max")
                    Dial("Exposure", $model.studio.adjustments.exposure, -2...2, ev: true)
                    Dial("Contrast", $model.studio.adjustments.contrast)
                    Dial("Highlights", $model.studio.adjustments.highlights)
                    Dial("Shadows", $model.studio.adjustments.shadows)
                    Dial("Whites", $model.studio.adjustments.whites)
                    Dial("Blacks", $model.studio.adjustments.blacks)
                    Divider().padding(.vertical, 5)
                    title("Color", "paintpalette")
                    Dial("Warmth", $model.studio.adjustments.warmth)
                    Dial("Tint", $model.studio.adjustments.tint)
                    Dial("Vibrance", $model.studio.adjustments.vibrance)
                    Dial("Saturation", $model.studio.adjustments.saturation)
                    Divider().padding(.vertical, 5)
                    title("Detail", "viewfinder")
                    Dial("Sharpen", $model.studio.adjustments.sharpen, 0...100)
                    Dial("Denoise", $model.studio.adjustments.denoise, 0...100)
                }.padding(.trailing, 8).disabled(!model.studio.enabled)
            }
            Divider()
            HStack {
                Button("Reset image") { model.resetImage() }
                Spacer()
                Text("Click a value to reset").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(18).frame(width: 335)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ComparisonOverlay: View {
    @ObservedObject var model: Monitor
    var body: some View {
        GeometryReader { proxy in
            if model.compare == .split && model.studio.enabled {
                let x = proxy.size.width * model.split
                Rectangle().fill(.white).frame(width: 2).position(x: x, y: proxy.size.height / 2)
                Image(systemName: "arrow.left.and.right").padding(8)
                    .background(.black.opacity(0.75), in: Circle()).position(x: x, y: proxy.size.height / 2)
                HStack {
                    Text("Original")
                    Spacer()
                    Text("Edited")
                }.font(.callout.bold()).shadow(radius: 2).padding(12)
            }
        }.contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("picture")).onChanged { gesture in
                    model.split = min(0.95, max(0.05, gesture.location.x / max(1, model.previewWidth)))
                }
            ).allowsHitTesting(model.compare == .split)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                model.previewWidth = $0
            }
    }
}
