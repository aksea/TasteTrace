import Foundation

enum Verdict: String, CaseIterable {
    case clear = "食物清晰"
    case absent = "没有食物"
    case unclear = "画面模糊"

    var displayName: String {
        switch self {
        case .clear: tr(rawValue, "Clear")
        case .absent: tr(rawValue, "No food")
        case .unclear: tr(rawValue, "Blurry")
        }
    }
}

protocol MealCamera: Sendable {
    func capture(attempt: Int) async throws -> Photo
}

protocol FoodVerifier: Sendable {
    func check(_ photo: Photo, attempt: Int) async throws -> Verdict
}

enum CaptureResult: Equatable {
    case saved(Meal, attempts: Int)
    case discarded(Verdict, attempts: Int)
    case duplicate
    case ended
}

/// One candidate per explicitly delimited meal, including discarded attempts.
/// The in-flight guard also covers simultaneous triggers while waiting for a camera or verifier.
@MainActor
final class CaptureSession {
    private(set) var active = false
    private var generation = 0
    let journal: any Journal

    init(journal: any Journal) { self.journal = journal }

    func handle(_ event: MealEvent, camera: any MealCamera, verifier: any FoodVerifier,
                stillEating: () -> Bool) async throws -> CaptureResult {
        if event == .ended {
            end()
            return .ended
        }
        guard !active else { return .duplicate }
        active = true
        let token = generation
        do {
            for attempt in 1...2 {
                let photo = try await camera.capture(attempt: attempt)
                guard token == generation else { return .ended }
                let verdict = try await verifier.check(photo, attempt: attempt)
                guard token == generation else { return .ended }
                try Task.checkCancellation()
                switch verdict {
                case .clear:
                    return .saved(try journal.save(photo, origin: .captured), attempts: attempt)
                case .unclear where attempt == 1 && stillEating():
                    continue
                default:
                    return .discarded(verdict, attempts: attempt)
                }
            }
            return .discarded(.unclear, attempts: 2)
        } catch {
            if token == generation { active = false }
            throw error
        }
    }

    func end() {
        generation += 1
        active = false
    }
}
