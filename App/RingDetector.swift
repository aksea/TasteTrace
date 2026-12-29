import Foundation
import CoreML

struct RingSample: Sendable {
    let milliseconds: Int
    let x, y, z: Float   // m/s², in the ring's original axis order
}

struct RingPrediction: Sendable {
    let milliseconds: Int
    let score: Double
    let event: MealEvent?
}

enum RingError: LocalizedError {
    case unavailable, invalidCSV, rate, tooShort, badOutput

    var errorDescription: String? {
        switch self {
        case .unavailable:
            tr("此版本未打包进食识别模型，请先按项目说明导出模型。",
               "The meal detection model is missing. Export it as described in the project guide.")
        case .invalidCSV:
            tr("请检查戒指 CSV 的毫秒时间戳和三轴加速度列，不能有空值或无效数值。",
               "Check the CSV for valid millisecond timestamps and all three acceleration values in every row.")
        case .rate:
            tr("请选择 50 Hz 的戒指记录，采样间隔中位数应为 20 毫秒。",
               "Choose a 50 Hz recording with a median sample interval of 20 ms.")
        case .tooShort:
            tr("需要至少一段连续的 1024 个采样点（约 20.48 秒）。",
               "Use at least 1,024 consecutive samples (about 20.48 seconds).")
        case .badOutput:
            tr("模型输出异常，未触发拍摄。",
               "Invalid model output. No photo was taken.")
        }
    }
}

protocol MotionScoring {
    func encode(_ xyz: [Float]) throws -> [Float]
    func score(_ features: [Float]) throws -> Double
}

/// Feed one chronological 50 Hz stream on a serial worker, never on the UI thread.
/// A new meal/session requires a new detector. A transport gap alone cannot re-arm it.
struct RingDetector<Model: MotionScoring> {
    let model: Model
    private var lastTime: Int?
    private var xyz: [Float] = []
    private var clips: [[Float]] = []
    private var trigger = MealTrigger()

    init(model: Model) { self.model = model }

    mutating func breakContinuity() {
        xyz.removeAll(keepingCapacity: true)
        clips.removeAll(keepingCapacity: true)
        trigger.breakContinuity()
    }

    mutating func ingest(_ sample: RingSample) throws -> RingPrediction? {
        let t = sample.milliseconds
        guard t >= 0, sample.x.isFinite, sample.y.isFinite, sample.z.isFinite else {
            breakContinuity()
            throw RingError.invalidCSV
        }
        if let lastTime, t <= lastTime || t - lastTime > 100 { breakContinuity() }
        lastTime = t
        xyz.append(sample.x)
        xyz.append(sample.y)
        xyz.append(sample.z)
        guard xyz.count == 256 * 3 else { return nil }
        do {
            let clip = try model.encode(xyz)
            xyz.removeAll(keepingCapacity: true)
            clips.append(clip)
            guard clips.count == 4 else { return nil }
            let score = try model.score(clips.flatMap { $0 })
            clips.removeFirst()
            guard (0...1).contains(score) else { throw RingError.badOutput }
            return RingPrediction(milliseconds: t, score: score, event: trigger.consume(score))
        } catch {
            breakContinuity()
            throw error
        }
    }
}

struct CoreMLMotion: MotionScoring {
    private static let featureCount = 256
    private let encoder: MLModel
    private let head: MLModel

    private static func resource(_ name: String) -> URL? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        return bundle.url(forResource: name, withExtension: "mlmodelc", subdirectory: "Models")
    }

    static var available: Bool { resource("RingEncoder59") != nil && resource("MealHead59") != nil }

    init() throws {
        guard let encoderURL = Self.resource("RingEncoder59"), let headURL = Self.resource("MealHead59")
        else { throw RingError.unavailable }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        encoder = try MLModel(contentsOf: encoderURL, configuration: config)
        head = try MLModel(contentsOf: headURL, configuration: config)
    }

    private func predict(_ model: MLModel, input: String, values: [Float], shape: [NSNumber],
                         output: String, count: Int) throws -> [Float] {
        try autoreleasepool {
            let array = try MLMultiArray(shape: shape, dataType: .float32)
            guard array.count == values.count else { throw RingError.badOutput }
            array.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, _ in
                _ = buffer.initialize(from: values)
            }
            let request = try MLDictionaryFeatureProvider(dictionary: [input: MLFeatureValue(multiArray: array)])
            let response = try model.prediction(from: request)
            guard let data = response.featureValue(for: output)?.multiArrayValue, data.count == count
            else { throw RingError.badOutput }
            let result = (0..<count).map { data[$0].floatValue }
            guard result.allSatisfy(\.isFinite) else { throw RingError.badOutput }
            return result
        }
    }

    func encode(_ xyz: [Float]) throws -> [Float] {
        try predict(encoder, input: "xyz", values: xyz, shape: [1, 256, 3], output: "embedding", count: Self.featureCount)
    }

    func score(_ features: [Float]) throws -> Double {
        try Double(predict(head, input: "features", values: features, shape: [1, 4, NSNumber(value: Self.featureCount)], output: "score", count: 1)[0])
    }
}
