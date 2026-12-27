import CoreBluetooth
import Combine
import Foundation

/// All CBCentralManager and CBPeripheral callbacks use the main dispatch queue.
/// Core ML runs in one ordered, bounded consumer off the main actor.
@MainActor
final class RingLink: NSObject, ObservableObject {
    enum Phase: String {
        case idle = "未连接"
        case waiting = "正在检查蓝牙"
        case scanning = "正在查找附近的戒指"
        case connecting = "正在连接"
        case services = "正在查找戒指服务"
        case channels = "正在检查读写通道"
        case subscribing = "正在订阅通知"
        case starting = "等待戒指确认"
        case awaiting = "已连接，等待第一包数据"
        case receiving = "正在接收数据"
        case stopping = "正在断开"

        var displayName: String {
            let english = switch self {
            case .idle: "Not connected"
            case .waiting: "Checking Bluetooth"
            case .scanning: "Searching for rings…"
            case .connecting: "Connecting…"
            case .services: "Finding ring services…"
            case .channels: "Checking data channels…"
            case .subscribing: "Enabling notifications…"
            case .starting: "Waiting for confirmation…"
            case .awaiting: "Connected. Waiting for data…"
            case .receiving: "Receiving data"
            case .stopping: "Disconnecting…"
            }
            return tr(rawValue, english)
        }
    }

    struct Device: Identifiable {
        let id: UUID
        let name: String?
        let rssi: Int
    }

    struct Stats {
        var packets = 0
        var rawCount = 0
        var continuous = 0
        var interruptions = 0
        var malformed = 0
        var rate: Double?
        var latest: RG101.Reading?
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var devices: [Device] = []
    @Published private var connectedName: String?
    @Published private(set) var notice: Notice?
    @Published private(set) var stats = Stats()
    @Published private(set) var score: Double?
    @Published private(set) var detected = false
    @Published private(set) var inferenceIssue: Notice?

    var displayName: String {
        Self.deviceLabel(connected: connectedName, advertised: phase == .connecting ? nil : scannedName)
    }

    private var central: CBCentralManager?
    private var found: [UUID: CBPeripheral] = [:]
    private var peer: CBPeripheral?
    private var scannedName: String?
    private var rx: CBCharacteristic?
    private var tx: CBCharacteristic?
    private var startWritePending = false
    private var timer: Task<Void, Never>?
    private var stream = RG101Stream()
    private var consumer: Task<Void, Never>?
    private var feed: AsyncStream<RG101Stream.Batch>.Continuation?
    private var generation = 0
    private var lastPacket = ContinuousClock.now
    private var lastDisplay = ContinuousClock.now
    private var badPackets = 0

    static func deviceLabel(connected: String?, advertised: String?) -> String {
        if let value = connected?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return value
        }
        return advertised ?? tr("智能戒指", "Smart ring")
    }

    func scan() {
        guard phase == .idle else { return }
        notice = nil
        stats = Stats()
        score = nil
        detected = false
        inferenceIssue = nil
        devices.removeAll()
        found.removeAll()
        phase = .waiting
        if let central {
            centralManagerDidUpdateState(central)
        } else {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    private func startScan(_ central: CBCentralManager) {
        phase = .scanning
        // Some RR_ advertisements only carry a local name.
        central.scanForPeripherals(withServices: nil)
        deadline(seconds: 15) { link in
            link.central?.stopScan()
            link.phase = .idle
            if link.devices.isEmpty {
                link.notice = .noDevice
            }
        }
    }

    func connect(_ device: Device) {
        guard phase == .scanning || phase == .idle, let central,
              let peripheral = found[device.id] else { return }
        guard central.state == .poweredOn else { scan(); return }
        central.stopScan()
        notice = nil
        scannedName = device.name
        peer = peripheral
        devices.removeAll()
        found.removeAll()
        peripheral.delegate = self
        phase = .connecting
        deadline(seconds: 12) { $0.fail(.connectionTimeout) }
        central.connect(peripheral)
    }

    func stop() {
        devices.removeAll()
        found.removeAll()
        guard phase != .idle, phase != .stopping else { return }
        notice = nil
        finish()
    }

    private func fail(_ reason: Notice, sendStop: Bool = true) {
        notice = reason
        finish(sendStop: sendStop)
    }

    private func finish(sendStop: Bool = true) {
        timer?.cancel()
        endInference()
        if central?.isScanning == true { central?.stopScan() }
        devices.removeAll()
        found.removeAll()
        if sendStop, let peer, let rx, peer.state == .connected, central?.state == .poweredOn,
           [.starting, .awaiting, .receiving].contains(phase) {
            phase = .stopping
            peer.writeValue(RG101.stop, for: rx, type: .withResponse)
            deadline(seconds: 2) { link in
                if link.notice == nil { link.notice = .stopTimeout }
                link.disconnect()
            }
        } else {
            disconnect()
        }
    }

    private func disconnect() {
        timer?.cancel()
        peer?.delegate = nil
        if let peer, peer.state != .disconnected, central?.state == .poweredOn {
            central?.cancelPeripheralConnection(peer)
        }
        startWritePending = false
        peer = nil
        scannedName = nil
        connectedName = nil
        rx = nil
        tx = nil
        phase = .idle
    }

    private func deadline(seconds: Int, action: @escaping @MainActor (RingLink) -> Void) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    private func checkFlow() {
        deadline(seconds: 1) { link in
            if link.lastPacket.duration(to: .now) > .milliseconds(3500) {
                link.fail(.streamTimeout)
            } else {
                link.checkFlow()
            }
        }
    }

    private func endInference() {
        generation += 1
        feed?.finish()
        feed = nil
        consumer?.cancel()
        consumer = nil
    }

    private func startInference() {
        guard CoreMLMotion.available else {
            inferenceIssue = .missingModel
            return
        }
        let (input, output) = AsyncStream<RG101Stream.Batch>.makeStream(bufferingPolicy: .bufferingOldest(64))
        feed = output
        let token = generation
        consumer = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                var detector = RingDetector(model: try CoreMLMotion())
                for await batch in input {
                    try Task.checkCancellation()
                    let prediction = try detector.ingest(batch)
                    if prediction != nil || batch.interrupted {
                        await self?.update(prediction, token: token)
                    }
                }
            } catch {
                if !Task.isCancelled { await self?.inferenceFailed(token: token) }
            }
        }
    }

    private func update(_ prediction: RingPrediction?, token: Int) {
        guard generation == token else { return }
        score = prediction?.score
        if prediction?.event == .candidate { detected = true }
    }

    private func inferenceFailed(token: Int) {
        guard generation == token else { return }
        endInference()
        inferenceIssue = .inferenceFailed
    }

    private func receive(_ packet: RG101.Packet) {
        guard phase == .awaiting || phase == .receiving,
              let batch = stream.accept(packet) else { return }
        lastPacket = .now
        let first = phase == .awaiting
        if first {
            phase = .receiving
            checkFlow()
            startInference()
        }
        if let rate = stream.rate, !(180...220).contains(rate), feed != nil {
            endInference()
            inferenceIssue = .unexpectedRate
        }
        if case .dropped = feed?.yield(batch) { inferenceFailed(token: generation) }
        if first || batch.interrupted || lastDisplay.duration(to: .now) >= .milliseconds(100) {
            lastDisplay = .now
            stats = Stats(packets: stream.packets, rawCount: stream.rawCount, continuous: stream.continuousCount,
                          interruptions: stream.interruptions, malformed: badPackets, rate: stream.rate,
                          latest: packet.readings.last)
        }
    }
}

extension RingLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard phase != .idle else { return }
        switch central.state {
        case .poweredOn:
            if phase == .waiting { startScan(central) }
        case .unauthorized: fail(.unauthorized)
        case .poweredOff: fail(.poweredOff)
        case .unsupported: fail(.unsupported)
        case .unknown, .resetting:
            if phase != .waiting { fail(.reset) }
        @unknown default: fail(.unavailable)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard phase == .scanning else { return }
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name = RG101.ringName(advertised ?? peripheral.name)
        guard name != nil || ((advertised ?? peripheral.name ?? "").isEmpty &&
              services.contains(CBUUID(string: RG101.service))) else { return }
        let id = peripheral.identifier
        found[id] = peripheral
        let device = Device(id: id, name: name, rssi: RSSI.intValue)
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if name != nil { devices[index] = device }
        } else { devices.append(device) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === peer, phase == .connecting else { return }
        connectedName = peripheral.name
        phase = .services
        deadline(seconds: 10) { $0.fail(.setupTimeout) }
        peripheral.discoverServices([CBUUID(string: RG101.service)])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === peer else { return }
        fail(.connectionFailed(error))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral === peer else { return }
        if phase != .stopping { notice = .disconnected(error) }
        endInference()
        disconnect()
    }
}

extension RingLink: @preconcurrency CBPeripheralDelegate {
    func peripheralDidUpdateName(_ peripheral: CBPeripheral) {
        guard peripheral === peer, peripheral.state == .connected, phase != .connecting else { return }
        connectedName = peripheral.name
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === peer, phase == .services else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: RG101.service) })
        else { fail(.missingService); return }
        phase = .channels
        peripheral.discoverCharacteristics([CBUUID(string: RG101.rx), CBUUID(string: RG101.tx)], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === peer, phase == .channels else { return }
        guard scannedName != nil || RG101.ringName(peripheral.name) != nil else {
            fail(.unverifiedName)
            return
        }
        connectedName = peripheral.name
        guard error == nil,
              let rx = service.characteristics?.first(where: { $0.uuid == CBUUID(string: RG101.rx) }),
              let tx = service.characteristics?.first(where: { $0.uuid == CBUUID(string: RG101.tx) }),
              rx.properties.contains(.write), tx.properties.contains(.notify)
        else { fail(.missingChannels); return }
        self.rx = rx
        self.tx = tx
        phase = .subscribing
        peripheral.setNotifyValue(true, for: tx)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === peer, characteristic === tx, phase != .stopping else { return }
        guard error == nil, characteristic.isNotifying else { fail(.subscriptionFailed); return }
        guard phase == .subscribing, let rx else { return }
        phase = .starting
        deadline(seconds: 7) { $0.fail(.startTimeout) }
        startWritePending = true
        peripheral.writeValue(RG101.start, for: rx, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === peer, characteristic === rx else { return }
        // Start and stop share RX. A quick cancel can queue both writes before
        // the first callback. Wait for the stop callback before disconnecting.
        if startWritePending {
            startWritePending = false
            if let error, phase != .stopping {
                fail(.startFailed(error), sendStop: false)
            }
        } else if phase == .stopping {
            if error != nil { notice = .stopFailed }
            disconnect()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === peer, characteristic === tx,
              [.starting, .awaiting, .receiving].contains(phase) else { return }
        guard error == nil, let value = characteristic.value else { fail(.readFailed); return }
        do {
            switch try RG101.decode(value) {
            case .acknowledgement(let result) where phase == .starting:
                guard result == 0 else {
                    fail(.rejected(result), sendStop: false)
                    return
                }
                stream = RG101Stream()
                badPackets = 0
                phase = .awaiting
                deadline(seconds: 5) { $0.fail(.noPacket) }
            case .imu(let packet): receive(packet)
            default: break
            }
        } catch RG101.ParseError.invalidAck {
            fail(.invalidAck)
        } catch {
            badPackets += 1
            stream.interrupt()
            stats.malformed = badPackets
            stats.interruptions = stream.interruptions
            stats.continuous = 0
            score = nil
        }
    }
}

// Keep the reason until display so a language change also updates pending alerts.
extension RingLink {
    enum Notice {
        case noDevice, connectionTimeout, stopTimeout, streamTimeout
        case missingModel, inferenceFailed, unexpectedRate
        case unauthorized, poweredOff, unsupported, reset, unavailable
        case setupTimeout, missingService, unverifiedName, missingChannels
        case subscriptionFailed, startTimeout, stopFailed, readFailed, noPacket, invalidAck
        case connectionFailed(Error?), disconnected(Error?), startFailed(Error), rejected(UInt16)

        var text: String {
            switch self {
            case .noDevice:
                tr("没找到戒指。请唤醒戒指，确认 M5 或其他手机已断开，再试一次。",
                   "No ring found. Wake it and disconnect it from the M5 or other phones, then scan again.")
            case .connectionTimeout:
                tr("连接超时，请检查戒指是否已被其他设备连接。",
                   "Connection timed out. Check if another device is connected to the ring.")
            case .stopTimeout:
                tr("停流写入超时，已断开连接。",
                   "The stop command timed out. The ring has been disconnected.")
            case .streamTimeout:
                tr("超过 3.5 秒没有收到有效 IMU 数据，请重新连接。",
                   "No valid IMU data for 3.5 seconds. Reconnect the ring.")
            case .missingModel:
                tr("未打包模型，仍可查看传感器读数。",
                   "No model installed. Sensor readings are still available.")
            case .inferenceFailed:
                tr("识别暂不可用，仍在接收数据。可断开后重试。",
                   "Detection unavailable. The ring is still streaming. Reconnect to retry.")
            case .unexpectedRate:
                tr("实测采样率偏离 200 Hz，已暂停识别。请检查固件。",
                   "Detection paused. The sample rate is outside the expected 200 Hz range. Check the firmware.")
            case .unauthorized:
                tr("请在系统设置中允许 TasteTrace 使用蓝牙。",
                   "Allow TasteTrace to use Bluetooth in Settings.")
            case .poweredOff:
                tr("蓝牙已关闭，请打开蓝牙后重试。",
                   "Turn on Bluetooth and try again.")
            case .unsupported:
                tr("此设备不支持蓝牙低功耗连接，请使用真机。",
                   "Use a physical device that supports Bluetooth Low Energy.")
            case .reset:
                tr("蓝牙连接已重置，请重试。",
                   "Bluetooth was reset. Try again.")
            case .unavailable:
                tr("蓝牙暂不可用。",
                   "Bluetooth is unavailable.")
            case .setupTimeout:
                tr("戒指服务发现或通知订阅超时。",
                   "Ring setup timed out. Reconnect the ring.")
            case .missingService:
                tr("没有找到戒指的 Nordic UART 服务。",
                   "Nordic UART Service not found on this ring.")
            case .unverifiedName:
                tr("无法确认 RR_ 戒指名称，未发送采集指令。请唤醒戒指后重新扫描。",
                   "Could not verify the RR_ ring name. Wake the ring and scan again.")
            case .missingChannels:
                tr("戒指缺少可写 RX 或可通知 TX 通道。",
                   "The ring lacks a writable RX or a TX channel with notifications.")
            case .subscriptionFailed:
                tr("无法订阅戒指通知。",
                   "Could not enable ring notifications.")
            case .startTimeout:
                tr("戒指未确认 IMU 启动，请检查固件版本和连接状态。",
                   "No IMU start confirmation. Check the firmware and connection.")
            case .stopFailed:
                tr("停流指令写入失败，已断开连接。",
                   "Could not send the stop command. The ring has been disconnected.")
            case .readFailed:
                tr("读取戒指通知失败。",
                   "Could not read a ring notification.")
            case .noPacket:
                tr("戒指已确认启动，但没有收到完整的 IMU 数据包。",
                   "The ring started, but no complete IMU packet arrived.")
            case .invalidAck:
                tr("启动确认包格式不符，请检查戒指固件。",
                   "Invalid start confirmation. Check the ring firmware.")
            case .connectionFailed(let error):
                tr("连接失败，请靠近戒指再试。", "Connection failed. Move closer to the ring and retry.") + code(error)
            case .disconnected(let error):
                tr("戒指已断开，请重新扫描。", "Ring disconnected. Scan again.") + code(error)
            case .startFailed(let error):
                tr("启动指令写入失败。", "Could not send the start command.") + code(error)
            case .rejected(let result):
                String(format: tr("戒指拒绝启动 IMU，返回码 0x%04X。", "The ring rejected IMU start (0x%04X)."), result)
            }
        }

        private func code(_ error: Error?) -> String {
            guard let error else { return "" }
            return " (\((error as NSError).code))"
        }
    }
}
