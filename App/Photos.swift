import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PhotoError: LocalizedError {
    case unreadable, missingExample
    var errorDescription: String? {
        switch self {
        case .unreadable: "无法读取这张照片，请换一张图片重试。"
        case .missingExample: "找不到示例餐图，请检查应用资源。"
        }
    }
}

enum FoodPhoto {
    static func decode(_ data: Data, limit: Int = 2400) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let result = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw PhotoError.unreadable }
        return result
    }

    static func jpeg(_ image: CGImage) throws -> Data {
        let buffer = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PhotoError.unreadable }
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.91] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw PhotoError.unreadable }
        return buffer as Data
    }

    static func photoDate(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let value = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssXXXXX"
            if let date = formatter.date(from: value + offset) { return date }
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: value)
    }

    static func readFile(_ url: URL) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}

/// Horizontal glasses frames supplied with the project. Timestamps in Weixin file names
/// are not capture times. Use explicit demo times and preserve the original framing.
enum Sample: Int, CaseIterable, Identifiable, Sendable {
    case rice = 2103, greens = 2101, closeRice = 2105, closeGreens = 2099
    case side = 2106, tray = 2100, riceWide = 2104, soup = 2107

    var id: Int { rawValue }
    var group: Self {
        switch self {
        case .greens, .closeGreens, .tray: .greens
        default: .rice
        }
    }
    var alternate: Self {
        if self == .rice { return .riceWide }
        if self == .greens { return .closeGreens }
        return group
    }

    func photo(at date: Date) throws -> Photo {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "Frame\(rawValue)", withExtension: "jpg")
        else { throw PhotoError.missingExample }
        return Photo(jpeg: try Data(contentsOf: url), takenAt: date)
    }

    var thumbnail: CGImage? {
        try? FoodPhoto.decode(photo(at: .now).jpeg, limit: 320)
    }

    static func examples(on day: Date) throws -> [Photo] {
        let calendar = Calendar.current
        return try [(Sample.rice, 12, 34), (Sample.greens, 18, 45)].map { sample, h, m in
            try sample.photo(at: calendar.date(bySettingHour: h, minute: m, second: 0, of: day) ?? day)
        }
    }
}
