import CoreImage

struct Lighting: Codable, Equatable {
    var exposure = 0.0
    var contrast = 0.0
    var highlights = 0.0
    var shadows = 0.0
    var whites = 0.0
    var blacks = 0.0
    var warmth = 0.0
    var tint = 0.0
    var saturation = 0.0
    var vibrance = 0.0
    var sharpen = 0.0
    var denoise = 0.0

    static let examples: [(String, Lighting)] = [
        (
            "Daylight",
            Lighting(contrast: 6, highlights: -18, shadows: 10, warmth: 4, vibrance: 8, sharpen: 12)
        ),
        (
            "Evening",
            Lighting(
                exposure: 0.25, contrast: 5, highlights: -12, shadows: 16, whites: 3, blacks: -3,
                warmth: -12, tint: 4, saturation: 3, vibrance: 7, sharpen: 14, denoise: 24)
        ),
        (
            "Backlit",
            Lighting(
                exposure: 0.35, highlights: -45, shadows: 35, whites: -12, vibrance: 9, sharpen: 8,
                denoise: 12)
        ),
    ]

    func apply(_ input: CIImage) -> CIImage {
        guard self != Lighting() else { return input }
        let bounds = input.extent
        var image = input.clampedToExtent()
        if denoise > 0 {
            image = image.applyingFilter(
                "CINoiseReduction",
                parameters: [
                    "inputNoiseLevel": 0.001 + denoise * 0.0006, "inputSharpness": 0.0,
                ])
        }
        if exposure != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: ["inputEV": exposure])
        }
        if warmth != 0 || tint != 0 {
            // Relative channel gains in linear light. Positive tint counters green.
            let w = warmth * 0.004
            let t = tint * 0.0025
            image = image.applyingFilter(
                "CIColorMatrix",
                parameters: [
                    "inputRVector": CIVector(x: exp(w + t), y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: exp(-t), z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: exp(-w + t), w: 0),
                ])
        }
        if contrast != 0 || shadows != 0 || highlights != 0 || whites != 0 || blacks != 0 {
            // Preserve the midpoint and keep control points ordered at the slider extremes.
            let low = blacks * 0.0011
            let high = 1 + whites * 0.0011
            let dark = min(0.47, max(low + 0.03, 0.25 + shadows * 0.0016 - contrast * 0.001))
            let light = max(0.53, min(high - 0.03, 0.75 + highlights * 0.0016 + contrast * 0.001))
            image = image.applyingFilter(
                "CIToneCurve",
                parameters: [
                    "inputPoint0": CIVector(x: 0, y: low), "inputPoint1": CIVector(x: 0.25, y: dark),
                    "inputPoint2": CIVector(x: 0.5, y: 0.5), "inputPoint3": CIVector(x: 0.75, y: light),
                    "inputPoint4": CIVector(x: 1, y: high),
                ])
        }
        if saturation != 0 {
            image = image.applyingFilter(
                "CIColorControls", parameters: ["inputSaturation": 1 + saturation / 100])
        }
        if vibrance != 0 {
            image = image.applyingFilter("CIVibrance", parameters: ["inputAmount": vibrance / 100])
        }
        if sharpen > 0 {
            image = image.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": sharpen / 100])
        }
        return image.cropped(to: bounds)
    }
}

struct LightingPreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var settings: Lighting
    var cameraEV: Double
}

struct Studio: Codable, Equatable {
    var adjustments = Lighting()
    var library = [LightingPreset]()
    var selected: UUID?
    var enabled = true
    var cameraEV = 0.0
    var selection: LightingPreset? { library.first { $0.id == selected } }
    var dirty: Bool {
        guard let item = selection else { return false }
        return item.settings != adjustments || abs(item.cameraEV - cameraEV) > 0.001
    }
    mutating func load(_ item: LightingPreset) {
        selected = item.id
        adjustments = item.settings
        cameraEV = item.cameraEV
        enabled = true
    }
    mutating func save(_ name: String, replacing id: UUID? = nil) {
        let item = LightingPreset(id: id ?? UUID(), name: name, settings: adjustments, cameraEV: cameraEV)
        library.removeAll { $0.id == item.id }
        library.append(item)
        library.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        selected = item.id
    }
    mutating func deleteSelected() {
        library.removeAll { $0.id == selected }
        selected = nil
    }
    static func restore(_ defaults: UserDefaults = .standard) -> Studio {
        guard let data = defaults.data(forKey: "studio.v1") else { return Studio() }
        return (try? JSONDecoder().decode(Studio.self, from: data)) ?? Studio()
    }
    func persist(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "studio.v1") }
    }
}
