import Foundation
@testable import TasteTrace

struct DemoCamera: MealCamera {
    let sample: Sample
    let date: Date
    func capture(attempt: Int) async throws -> Photo {
        let frame = attempt == 1 ? sample : sample.alternate
        return try frame.photo(at: date.addingTimeInterval(TimeInterval(attempt - 1)))
    }
}

struct ScriptedVerifier: FoodVerifier {
    let first: Verdict
    let second: Verdict
    func check(_ photo: Photo, attempt: Int) async throws -> Verdict {
        attempt == 1 ? first : second
    }
}

/// Replays the first 8 GRU scores of the held-out S001 recording, up to its first trigger.
/// This runs immediately, without the sensor or a model. Timing never sets the photo date.
struct ReplaySource: EventSource {
    struct Score {
        let sampleEnd: Int
        let value: Double
    }

    private var rows: [Score]
    init(rows: [Score] = [
        Score(sampleEnd: 1024, value: 0.9897785), Score(sampleEnd: 1280, value: 0.9566778),
        Score(sampleEnd: 1536, value: 0.7043117), Score(sampleEnd: 1792, value: 0.8574008),
        Score(sampleEnd: 2048, value: 0.7710309), Score(sampleEnd: 2304, value: 0.9891762),
        Score(sampleEnd: 2560, value: 0.9748302), Score(sampleEnd: 2816, value: 0.9907659)
    ]) {
        self.rows = rows
    }

    mutating func nextEvent() -> MealEvent? {
        defer { rows = [] }
        var trigger = EatingTrigger()
        for row in rows {
            if let event = trigger.consume(sampleEnd: row.sampleEnd, score: row.value) { return event }
        }
        return nil
    }
}
