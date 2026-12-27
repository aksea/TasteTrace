import Foundation

enum MealEvent: Equatable {
    case candidate, ended
}

struct MealTrigger {
    static let threshold = 0.90
    static let consecutive = 4

    private var signal = EatingTrigger()
    private var fired = false

    mutating func breakContinuity() { signal = EatingTrigger() }

    mutating func consume(_ score: Double) -> MealEvent? {
        guard !fired, let event = signal.consume(score: score) else { return nil }
        fired = true
        return event
    }
}

/// Detect each uninterrupted run. Live sessions latch the first event until the meal ends.
struct EatingTrigger {
    private var streak = 0
    private var previous: Int?

    mutating func consume(sampleEnd: Int? = nil, score: Double) -> MealEvent? {
        if let sampleEnd, let previous, sampleEnd - previous != 256 { streak = 0 }
        previous = sampleEnd
        guard score >= MealTrigger.threshold else { streak = 0; return nil }
        guard streak < MealTrigger.consecutive else { return nil }
        streak += 1
        guard streak == MealTrigger.consecutive else { return nil }
        return .candidate
    }
}

protocol EventSource {
    mutating func nextEvent() -> MealEvent?
}

/// Replays the first 14 teacher59 GRU scores (small0) of the held-out S001 recording, up to its first trigger.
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
        Score(sampleEnd: 2560, value: 0.93604165), Score(sampleEnd: 2816, value: 0.9705474),
        Score(sampleEnd: 3072, value: 0.86860746), Score(sampleEnd: 3328, value: 0.6099684),
        Score(sampleEnd: 3584, value: 0.9568226), Score(sampleEnd: 3840, value: 0.9886929),
        Score(sampleEnd: 4096, value: 0.97918105), Score(sampleEnd: 4352, value: 0.99706)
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
