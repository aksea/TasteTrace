import Foundation

enum MealEvent: Equatable {
    case candidate, ended
}

struct MealTrigger {
    static let threshold = 0.90
    static let consecutive = 3

    private var streak = 0
    private var fired = false

    mutating func breakContinuity() { streak = 0 }

    mutating func consume(_ score: Double) -> MealEvent? {
        guard !fired else { return nil }
        streak = score >= Self.threshold ? streak + 1 : 0
        guard streak == Self.consecutive else { return nil }
        fired = true
        return .candidate
    }
}

protocol EventSource {
    mutating func nextEvent() -> MealEvent?
}

/// Replays the first 8 teacher59 GRU scores (small0) of the held-out S001 recording, up to its first trigger.
/// This runs immediately, without the sensor or a model. Timing never sets the photo date.
struct ReplaySource: EventSource {
    struct Score {
        let sampleEnd: Int
        let value: Double
    }

    private var rows: [Score]
    init(rows: [Score] = [
        Score(sampleEnd: 1024, value: 0.95345676), Score(sampleEnd: 1280, value: 0.95944345),
        Score(sampleEnd: 1536, value: 0.5352309), Score(sampleEnd: 1792, value: 0.5892943),
        Score(sampleEnd: 2048, value: 0.642597), Score(sampleEnd: 2304, value: 0.94009495),
        Score(sampleEnd: 2560, value: 0.93604165), Score(sampleEnd: 2816, value: 0.9705474)
    ]) {
        self.rows = rows
    }

    mutating func nextEvent() -> MealEvent? {
        defer { rows = [] }
        var trigger = MealTrigger()
        var previous: Int?
        for row in rows {
            if let previous, row.sampleEnd - previous != 256 { trigger.breakContinuity() }
            previous = row.sampleEnd
            if let event = trigger.consume(row.value) { return event }
        }
        return nil
    }
}
