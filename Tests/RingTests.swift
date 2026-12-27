import Foundation
import Testing
@testable import TasteTrace

private struct HighScore: MotionScoring {
    func encode(_ xyz: [Float]) -> [Float] {
        #expect(xyz.count == 256 * 3)
        return [xyz[0]]
    }
    func score(_ features: [Float]) -> Double {
        #expect(features.count == 4)
        return 0.9
    }
}

@Test func streamingResetsAndSingleTrigger() throws {
    var detector = RingDetector(model: HighScore())
    func feed(_ start: Int, _ count: Int) throws -> [RingPrediction] {
        try (0..<count).compactMap { i in
            try detector.ingest(RingSample(milliseconds: start + i * 20, x: 1, y: 2, z: 3))
        }
    }
    #expect(try feed(0, 1281).count == 2)
    // Lose both a partial clip and two high scores at a 101 ms gap.
    let segment = try feed(25701, 1280)
    #expect(segment.count == 2)
    #expect(segment.allSatisfy { $0.event == nil })
    let restart = try feed(0, 2048)
    #expect(restart.map(\.milliseconds) == [20460, 25580, 30700, 35820, 40940])
    #expect(restart.compactMap(\.event) == [.candidate])
    #expect(restart[2].event == nil)
    #expect(restart[3].event == .candidate)
    #expect(try feed(60000, 1792).compactMap(\.event).isEmpty)
}

private func wave(step: Int = 20, invalid: Bool = false) throws -> RingRecording {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".csv")
    defer { try? FileManager.default.removeItem(at: url) }
    var csv = "extra,accel_z_ms2,timestamp_unix_ms,accel_y_ms2,accel_x_ms2\r\n"
    for i in 0..<2560 {
        let x = invalid && i == 1 ? "NaN" : String(Double(i % 53 - 26) / 8)
        let y = Double(i % 71 - 35) / 16
        let z = 9 + Double(i % 7) / 8
        csv += "\"a,b\",\(z),\(i * step),\(y),\(x)\r\n"
    }
    try csv.write(to: url, atomically: true, encoding: .utf8)
    return try RingRecording(url: url)
}

@Test func csvFormatAndRate() throws {
    let recording = try wave()
    #expect(recording.samples.first?.x == -3.25)
    #expect(recording.samples.first?.y == -2.1875)
    #expect(recording.samples.first?.z == 9)
    #expect(try recording.replay(model: HighScore()).compactMap(\.event) == [.candidate])
    #expect(throws: RingError.rate) { try wave(step: 10) }
    #expect(throws: RingError.invalidCSV) { try wave(invalid: true) }
}

@Test(.enabled(if: CoreMLMotion.available, "Run Model/prepare.sh for Core ML parity"))
func coreMLMatchesTrainingPipeline() throws {
    // Reference from the original teacher59 patch-8 network and its full-data GRU.
    let expected = [0.06359126, 0.06589226, 0.06012606, 0.05134904, 0.05889894, 0.05667077, 0.03026341]
    let predictions = try wave().replay(model: CoreMLMotion())
    #expect(predictions.count == expected.count)
    for (p, value) in zip(predictions, expected) {
        #expect(abs(p.score - value) < 0.0005)
        #expect(p.event == nil)
    }
}

@Test func insufficientAndBrokenCSV() throws {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".csv")
    defer { try? FileManager.default.removeItem(at: url) }
    func write(_ text: String) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    try write("timestamp_unix_ms,accel_x_ms2\n0,1\n")
    #expect(throws: RingError.invalidCSV) { try RingRecording(url: url) }
    let header = "timestamp_unix_ms,accel_x_ms2,accel_y_ms2,accel_z_ms2\n"
    try write(header + "0,1,2,3\n")
    #expect(throws: RingError.tooShort) { try RingRecording(url: url) }
    let fragment = (0..<600).map { "\($0 * 20),1,2,3\n" }.joined()
    try write(header + fragment + fragment)
    let broken = try RingRecording(url: url)
    #expect(throws: RingError.tooShort) { try broken.replay(model: HighScore()) }
}
