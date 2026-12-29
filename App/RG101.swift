import Foundation

/// RG101 Nordic UART Service. Only enable the IMU stream used by TasteTrace.
enum RG101 {
    static let service = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    static let rx = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    static let tx = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"
    static let start = Data([0x21, 0, 200, 0, 200, 0, 0xd0, 7, 16, 10, 0, 0])
    static let stop = Data([0x21, 1])

    static func ringName(_ name: String?) -> String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              name.uppercased().hasPrefix("RR_"), name.count > 3 else { return nil }
        return name
    }

    struct Reading: Equatable, Sendable {
        let acceleration: SIMD3<Int16>
        let gyro: SIMD3<Int16>

        var metersPerSecondSquared: SIMD3<Float> {
            SIMD3<Float>(acceleration) * (9.80665 / 2048)
        }
    }

    struct Packet: Sendable {
        let sequence: UInt16
        let tail: UInt32  // Ring uptime at the last sample in this notification, ms.
        let readings: [Reading]
    }

    enum Message {
        case acknowledgement(UInt16)
        case imu(Packet)
        case other
    }

    enum ParseError: Error { case invalidAck, invalidIMU }

    static func decode(_ value: Data) throws -> Message {
        let bytes = Array(value)
        func word(_ i: Int) -> UInt16 { UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8 }
        func axes(_ i: Int) -> SIMD3<Int16> {
            SIMD3(Int16(bitPattern: word(i)), Int16(bitPattern: word(i + 2)), Int16(bitPattern: word(i + 4)))
        }
        if bytes.starts(with: [0x3b, 0x87, 1, 0x21, 0]) {
            guard bytes.count == 7 else { throw ParseError.invalidAck }
            return .acknowledgement(word(5))
        }
        guard bytes.starts(with: [0x21, 2]) else { return .other }
        guard bytes.count >= 9, bytes.count <= 244, bytes[4] > 0,
              bytes.count == 9 + Int(bytes[4]) * 12 else { throw ParseError.invalidIMU }
        let readings = stride(from: 9, to: bytes.count, by: 12).map {
            Reading(acceleration: axes($0), gyro: axes($0 + 6))
        }
        return .imu(Packet(sequence: word(2), tail: UInt32(word(5)) | UInt32(word(7)) << 16,
                           readings: readings))
    }
}

/// Bridge 200 Hz notifications to the 50 Hz model. Four-sample groups can cross
/// packet boundaries. Neither phone callback timing nor wall-clock changes set the cadence.
struct RG101Stream {
    struct Batch: Sendable {
        let samples: [RingSample]
        let interrupted: Bool
    }

    private var lastSequence: UInt16?
    private var lastTail: UInt32?
    private var time = 0
    private var sum = SIMD3<Float>.zero
    private var partial = 0
    private var rateStart = 0
    private var rateCount = 0
    private(set) var rate: Double?
    private(set) var interruptions = 0
    private(set) var packets = 0
    private(set) var rawCount = 0
    private(set) var continuousCount = 0

    mutating func interrupt() {
        interruptions += 1
        lastSequence = nil
        lastTail = nil
        partial = 0
        sum = .zero
        continuousCount = 0
        rate = nil
        rateCount = 0
    }

    mutating func accept(_ packet: RG101.Packet) -> Batch? {
        let count = packet.readings.count
        guard count > 0 else { return nil }
        if packet.sequence == lastSequence && packet.tail == lastTail { return nil }
        let duration = count * 5
        var interrupted = lastTail == nil
        if let lastTail, let lastSequence {
            let delta = Int(Int32(bitPattern: packet.tail &- lastTail))
            if packet.sequence != lastSequence &+ 1 || delta <= 0 || abs(delta - duration) > 25 {
                interrupt()
                interrupted = true
            } else {
                time += delta
                rateCount += count
                if time - rateStart >= 1000 {
                    rate = Double(rateCount) * 1000 / Double(time - rateStart)
                    rateStart = time
                    rateCount = 0
                }
            }
        }
        if interrupted {
            time = max(Int(packet.tail), duration)
            rateStart = time
        }
        lastTail = packet.tail
        lastSequence = packet.sequence
        packets += 1
        rawCount += count
        var samples = [RingSample]()
        for (i, reading) in packet.readings.enumerated() {
            sum += reading.metersPerSecondSquared
            partial += 1
            if partial == 4 {
                let xyz = sum / 4
                let stamp = time - (count - 1 - i) * 5
                samples.append(RingSample(milliseconds: stamp, x: xyz.x, y: xyz.y, z: xyz.z))
                partial = 0
                sum = .zero
            }
        }
        continuousCount += samples.count
        return Batch(samples: samples, interrupted: interrupted)
    }
}

extension RingDetector {
    mutating func ingest(_ batch: RG101Stream.Batch) throws -> RingPrediction? {
        if batch.interrupted { breakContinuity() }
        // An RG101 notification contains at most 19 raw samples, hence at most one score.
        var prediction: RingPrediction?
        for sample in batch.samples {
            if let next = try ingest(sample) { prediction = next }
        }
        return prediction
    }
}
