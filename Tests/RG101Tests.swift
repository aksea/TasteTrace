import Foundation
import Testing
@testable import TasteTrace

@Test func rg101Handshake() throws {
    #expect(RG101.ringName(" rr_123 ") == "rr_123")
    #expect(RG101.ringName("RR_") == nil)
    #expect(RG101.ringName("Polar H10") == nil)
    #expect(Array(RG101.start) == [33, 0, 200, 0, 200, 0, 208, 7, 16, 10, 0, 0])
    #expect(Array(RG101.stop) == [33, 1])
    let prefix: [UInt8] = [0x3b, 0x87, 1, 0x21, 0]
    for result: UInt16 in [0, 0x1234] {
        let data = Data(prefix + [UInt8(truncatingIfNeeded: result), UInt8(result >> 8)])
        guard case .acknowledgement(let word) = try RG101.decode(data) else {
            Issue.record("Could not read IMU acknowledgement")
            return
        }
        #expect(word == result)
    }
    #expect(throws: RG101.ParseError.invalidAck) { try RG101.decode(Data(prefix)) }
    guard case .other = try RG101.decode(Data([0x24, 8, 1, 0])) else {
        Issue.record("PPG must not enter the IMU pipeline")
        return
    }
}

@Test func rg101PacketLayout() throws {
    // M5 test_export.py: struct.pack("<BBHB I 6h", 0x21, 2, 9, 1, 100, 1, 2, 3, -4, -5, -6).
    let frame = Data([0x21, 2, 9, 0, 1, 100, 0, 0, 0, 1, 0, 2, 0, 3, 0, 252, 255, 251, 255, 250, 255])
    guard case .imu(let packet) = try RG101.decode(frame) else {
        Issue.record("Missing IMU packet")
        return
    }
    #expect(packet.sequence == 9)
    #expect(packet.tail == 100)
    #expect(packet.readings == [RG101.Reading(acceleration: SIMD3(1,2,3), gyro: SIMD3(-4,-5,-6))])
    for i in 2..<frame.count {
        #expect(throws: RG101.ParseError.invalidIMU) { try RG101.decode(frame.prefix(i)) }
    }
    #expect(throws: RG101.ParseError.invalidIMU) { try RG101.decode(frame + Data([0])) }
    #expect(throws: RG101.ParseError.invalidIMU) { try RG101.decode(Data([33,2,0,0,0,0,0,0,0])) }
}

private func packet(_ sequence: UInt16, _ tail: UInt32, _ count: Int, x: Int16 = 2048) -> RG101.Packet {
    let reading = RG101.Reading(acceleration: SIMD3(x, -2048, 0), gyro: SIMD3(123, 345, -555))
    return RG101.Packet(sequence: sequence, tail: tail, readings: Array(repeating: reading, count: count))
}

@Test func rg101ContinuousDownsampling() throws {
    var stream = RG101Stream()
    let start = packet(.max, UInt32.max - 19, 10)
    let firstResult = stream.accept(start)
    let first = try #require(firstResult)
    #expect(first.samples.count == 2)
    #expect(stream.accept(start) == nil)
    let nextResult = stream.accept(packet(0, 30, 10, x: -2048))
    let next = try #require(nextResult)
    #expect(!next.interrupted)
    #expect(next.samples.count == 3)
    let all = first.samples + next.samples
    for (a,b) in zip(all, all.dropFirst()) { #expect(b.milliseconds - a.milliseconds == 20) }
    #expect(abs(all[0].x - 9.80665) < 0.00001)
    #expect(abs(all[2].x) < 0.00001)
    #expect(abs(all[4].y + 9.80665) < 0.00001)
    #expect(stream.packets == 2 && stream.rawCount == 20)
    #expect(stream.interruptions == 0)
}

@Test func rg101BreaksAndClockReset() throws {
    var stream = RG101Stream()
    _ = stream.accept(packet(3, 150, 10))
    let jumpResult = stream.accept(packet(5, 250, 10, x: 0))
    let jump = try #require(jumpResult)
    #expect(jump.interrupted && jump.samples.count == 2)
    #expect(jump.samples.allSatisfy { $0.x == 0 })
    #expect(stream.continuousCount == 2)
    #expect(stream.accept(packet(6, 80, 10))?.interrupted == true)
    #expect(stream.accept(packet(7, 580, 10))?.interrupted == true)
    stream.interrupt()
    #expect(stream.continuousCount == 0 && stream.interruptions == 4)
}

private struct ConstantScore: MotionScoring {
    func encode(_ xyz: [Float]) -> [Float] { [xyz[0]] }
    func score(_ features: [Float]) -> Double { MealTrigger.threshold }
}

@Test func rg101LiveTriggerCannotSpanLostPacket() throws {
    var stream = RG101Stream()
    var detector = RingDetector(model: ConstantScore())
    var predictions = [RingPrediction]()
    // Two high scores, then skip one packet. The new run must warm up again.
    for i in 1...1300 where i != 513 {
        let batchResult = stream.accept(packet(UInt16(i), UInt32(i * 50), 10))
        let batch = try #require(batchResult)
        if let result = try detector.ingest(batch) { predictions.append(result) }
    }
    #expect(stream.rate == 200)
    #expect(stream.interruptions == 1)
    #expect(predictions.count == 6)
    #expect(predictions.compactMap(\.event) == [.candidate])
    #expect(predictions.first(where: { $0.event != nil })?.milliseconds == 513 * 50 + 1536 * 20)
}

@MainActor @Test func ringDeviceLabel() {
    #expect(RingLink().displayName == "智能戒指")
    #expect(RingLink.deviceLabel(connected: nil, advertised: nil) == "智能戒指")
    #expect(RingLink.deviceLabel(connected: "  ", advertised: "RR_123") == "RR_123")
    #expect(RingLink.deviceLabel(connected: "RR_1234", advertised: "RR_123") == "RR_1234")
    #expect(RingLink.deviceLabel(connected: "我的戒指", advertised: "RR_123") == "我的戒指")
}
