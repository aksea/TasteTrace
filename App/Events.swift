import Foundation

enum MealEvent: Equatable {
    case candidate, ended
}

protocol EventSource {
    mutating func nextEvent() -> MealEvent?
}

/// One candidate after three consecutive high scores at the model's window stride.
/// CaptureSession owns suppression for the remainder of the current meal.
struct EatingTrigger {
    private var streak = 0
    private var previous: Int?

    mutating func consume(sampleEnd: Int, score: Double) -> MealEvent? {
        if let previous, sampleEnd - previous != 256 { streak = 0 }
        previous = sampleEnd
        guard score >= 0.8 else {
            streak = 0
            return nil
        }
        guard streak < 3 else { return nil }
        streak += 1
        return streak == 3 ? .candidate : nil
    }
}
