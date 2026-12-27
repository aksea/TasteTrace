import Testing
@testable import TasteTrace

@Test func firstTrigger() {
    var source = ReplaySource()
    #expect(source.nextEvent() == .candidate)
    #expect(source.nextEvent() == nil)
}

@Test func thresholdAndContinuity() {
    func trigger(_ values: [Double], _ ends: [Int]) -> MealEvent? {
        var replay = ReplaySource(rows: zip(values, ends).map { .init(sampleEnd: $1, value: $0) })
        return replay.nextEvent()
    }
    #expect(trigger([0.8,0.8,0.8], [1024,1280,1536]) == nil)
    #expect(trigger([0.9,0.9], [1024,1280]) == nil)
    #expect(trigger([0.9,0.9,0.9], [1024,1280,1536]) == .candidate)
    #expect(trigger([1,1,0.8999,1,1], [1024,1280,1536,1792,2048]) == nil)
    #expect(trigger([1,1,1], [1024,1280,1792]) == nil)
}

@Test func triggerFiresOncePerStreak() {
    var signal = EatingTrigger()
    let results = [0.95, 0.95, 0.93, 0.99, 0.89, 0.91, 0.94, 0.99].enumerated().compactMap {
        signal.consume(sampleEnd: $0.offset * 256, score: $0.element)
    }
    #expect(results == [.candidate, .candidate])
}
