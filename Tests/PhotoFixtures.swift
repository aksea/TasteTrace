import Foundation
#if SWIFT_PACKAGE
@testable import TasteTrace
#endif

/// Original sample images used by tests and the standalone preview only.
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
        else { throw CocoaError(.fileNoSuchFile) }
        return Photo(jpeg: try Data(contentsOf: url), takenAt: date)
    }
}
