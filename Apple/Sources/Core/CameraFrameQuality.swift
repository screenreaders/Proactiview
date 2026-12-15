import Foundation

enum CameraCapturePreset: String, Equatable, Sendable {
    case vga640x480
    case hd1280x720
    case hd1920x1080
}

enum CameraFrameQuality: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case low
    case medium
    case high

    static let `default` = CameraFrameQuality.high

    var preferenceValue: String { rawValue }

    var metaWidth: Int {
        switch self {
        case .low: 360
        case .medium: 504
        case .high: 720
        }
    }

    var metaHeight: Int {
        switch self {
        case .low: 640
        case .medium: 896
        case .high: 1_280
        }
    }

    var phoneReferenceWidth: Int {
        switch self {
        case .low: 360
        case .medium: 960
        case .high: 1_920
        }
    }

    var phoneReferenceHeight: Int {
        switch self {
        case .low: 640
        case .medium: 540
        case .high: 1_080
        }
    }

    var phoneCapturePreset: CameraCapturePreset {
        switch self {
        case .low: .vga640x480
        case .medium: .hd1280x720
        case .high: .hd1920x1080
        }
    }

    func phoneFrameScale(sourceWidth: Double, sourceHeight: Double) -> Double? {
        guard sourceWidth.isFinite, sourceHeight.isFinite,
              sourceWidth > 0, sourceHeight > 0 else { return nil }
        let sourceArea = sourceWidth * sourceHeight
        let targetArea = Double(phoneReferenceWidth) * Double(phoneReferenceHeight)
        guard sourceArea.isFinite, sourceArea > 0 else { return nil }
        return min(1, sqrt(targetArea / sourceArea))
    }

    static func fromPreference(_ value: String?) -> CameraFrameQuality {
        guard let value else { return .default }
        return CameraFrameQuality(rawValue: value.lowercased()) ?? .default
    }

    func closestOutputAreaIndex(_ areas: [Int64]) -> Int? {
        let target = Int64(phoneReferenceWidth * phoneReferenceHeight)
        var bestIndex: Int?
        var bestDistance = Int64.max

        for (index, area) in areas.enumerated() where area > 0 {
            let distance = area >= target ? area - target : target - area
            if distance < bestDistance {
                bestIndex = index
                bestDistance = distance
            }
        }
        return bestIndex
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = (try? container.decode(String.self))
        self = CameraFrameQuality.fromPreference(value)
    }
}
