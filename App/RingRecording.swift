import Foundation
import TabularData

struct RingRecording {
    let samples: [RingSample]

    init(url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let names = ["timestamp_unix_ms", "accel_x_ms2", "accel_y_ms2", "accel_z_ms2"]
        let types: [CSVType] = [.integer, .float, .float, .float]
        let frame: DataFrame
        do {
            frame = try DataFrame(contentsOfCSVFile: url, columns: names,
                                  types: Dictionary(uniqueKeysWithValues: zip(names, types)))
        } catch { throw RingError.invalidCSV }
        guard Set(frame.columns.map(\.name)) == Set(names) else { throw RingError.invalidCSV }
        let times = frame[names[0], Int.self]
        let xs = frame[names[1], Float.self]
        let ys = frame[names[2], Float.self]
        let zs = frame[names[3], Float.self]
        guard times.count >= 1024 else { throw RingError.tooShort }
        var rows = [RingSample]()
        rows.reserveCapacity(times.count)
        for i in times.indices {
            guard let t = times[i], t >= 0, let x = xs[i], let y = ys[i], let z = zs[i],
                  x.isFinite, y.isFinite, z.isFinite else { throw RingError.invalidCSV }
            rows.append(RingSample(milliseconds: t, x: x, y: y, z: z))
        }
        let gaps = zip(rows, rows.dropFirst()).map { $1.milliseconds - $0.milliseconds }.sorted()
        guard Double(gaps[(gaps.count - 1) / 2]) + Double(gaps[gaps.count / 2]) == 40
        else { throw RingError.rate }
        samples = rows
    }

    func replay(model: some MotionScoring) throws -> [RingPrediction] {
        var detector = RingDetector(model: model)
        var predictions: [RingPrediction] = []
        for (i, sample) in samples.enumerated() {
            if i.isMultiple(of: 256) { try Task.checkCancellation() }
            if let result = try detector.ingest(sample) { predictions.append(result) }
        }
        guard !predictions.isEmpty else { throw RingError.tooShort }
        return predictions
    }

    struct Report: Sendable {
        let count: Int
        let peak: Double
        let first: RingPrediction?
        let start: Int
    }

    static func analyze(_ url: URL) async throws -> Report {
        let recording = try RingRecording(url: url)
        try Task.checkCancellation()
        let scores = try recording.replay(model: CoreMLMotion())
        return Report(count: scores.count, peak: scores.map(\.score).max() ?? 0,
                      first: scores.first { $0.event != nil }, start: recording.samples[0].milliseconds)
    }
}
