import SwiftUI

struct RingPanel: View {
    @ObservedObject var link: RingLink
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            PanelHeading(title: tr("连接戒指", "Connect ring")).padding(.horizontal, 20).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "wave.3.right.circle.fill")
                            .font(.system(size: 36)).foregroundStyle(Palette.green)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(link.displayName).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                            Text(link.phase.displayName).font(.subheadline).foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if link.phase == .receiving {
                            Circle().fill(.green).frame(width: 10, height: 10)
                        } else if link.phase != .idle {
                            ProgressView().controlSize(.small)
                        }
                    }.padding(18).frame(minHeight: 86).card(20, shadow: false)
                    if let notice = link.notice {
                        Text(notice.text).font(.callout).foregroundStyle(Palette.green)
                    }
                    ForEach(link.devices) { device in
                        Button { link.connect(device) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name ?? tr("未命名的 NUS 设备", "Unnamed NUS device")).font(.headline)
                                    Text(tr("设备尾号 ", "ID ") + "\(device.id.uuidString.suffix(4)) · \(device.rssi) dBm")
                                        .font(.caption).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Palette.green)
                            }.padding(16).card(16, shadow: false)
                        }.buttonStyle(.plain)
                    }
                    if link.stats.latest != nil { telemetry }
                    if link.phase == .awaiting && link.stats.malformed > 0 {
                        Text(tr("已收到 \(link.stats.malformed) 个格式异常的数据包。", "Invalid packets: \(link.stats.malformed)"))
                            .font(.callout)
                    }
                }.padding(20)
            }
            Button {
                if link.phase == .idle { link.scan() } else { link.stop() }
            } label: {
                Text(actionTitle)
            }.buttonStyle(FilledAction()).disabled(link.phase == .stopping)
                .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .onDisappear { link.stop() }
        .onChange(of: phase) { if phase == .background { link.stop() } }
    }

    private var actionTitle: String {
        switch link.phase {
        case .idle: link.stats.latest == nil && link.devices.isEmpty ? tr("扫描附近戒指", "Scan for rings") : tr("重新扫描", "Scan again")
        case .waiting, .scanning: tr("停止扫描", "Stop scanning")
        case .stopping: tr("正在断开…", "Disconnecting…")
        case .receiving, .awaiting: tr("停止采集并断开", "Stop and disconnect")
        default: tr("取消连接", "Cancel connection")
        }
    }

    @ViewBuilder private var telemetry: some View {
        if let reading = link.stats.latest {
            VStack(alignment: .leading, spacing: 12) {
                Text(link.phase == .receiving ? tr("实时读数", "Live readings") : tr("最后一次读数", "Last readings")).font(.headline)
                let a = reading.metersPerSecondSquared
                axes(tr("加速度 · m/s²", "Acceleration · m/s²"), values: [a.x, a.y, a.z].map { String(format: "%.2f", $0) })
                let g = reading.gyro
                axes(tr("角速度 · 原始值", "Gyroscope · raw"), values: [g.x, g.y, g.z].map { String($0) })
            }
            .padding(18).card(20)
            VStack(spacing: 9) {
                let stats = link.stats
                let packets = tr("\(stats.packets) 包 · \(stats.rawCount) 点",
                                 "\(stats.packets) pkts · \(stats.rawCount) samples")
                metric(tr("收到的数据", "Received"), value: packets)
                metric(tr("实测采样率", "Sample rate"), value: link.stats.rate.map { String(format: "%.1f Hz", $0) } ?? tr("等待数据", "Waiting for data"))
                metric(tr("中断 / 异常包", "Gaps / invalid packets"), value: "\(link.stats.interruptions) / \(link.stats.malformed)")
            }.font(.subheadline).monospacedDigit().padding(16).card(16, shadow: false)
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("进食识别", "Meal detection")).font(.headline)
                if let issue = link.inferenceIssue {
                    Text(issue.text)
                } else {
                    if link.detected {
                        Label(tr("本次已检测到进食候选", "Possible meal detected"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.green)
                    }
                    if let score = link.score {
                        Text(String(format: tr("最近得分 %.3f", "Latest score %.3f"), locale: AppLanguage.current.locale, score)).monospacedDigit()
                    } else if link.phase == .receiving {
                        let count = min(link.stats.continuous, 1024)
                        ProgressView(value: Double(count), total: 1024).accessibilityHidden(true)
                        Text(tr("采集中 · \(count) / 1024 点", "Collecting · \(count) / 1024 samples"))
                    } else {
                        Text(tr("暂无评分", "No score yet"))
                    }
                }
            }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(16).card(16, shadow: false)
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).foregroundStyle(Palette.muted).fixedSize()
                Spacer()
                Text(value).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Palette.muted)
                Text(value)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }

    private func axes(_ title: String, values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Palette.muted)
            HStack {
                ForEach(0..<3, id: \.self) { index in
                    Text(["X", "Y", "Z"][index] + " " + values[index])
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
