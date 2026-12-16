import SwiftUI

struct RingPanel: View {
    @ObservedObject var link: RingLink
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            PanelHeading(title: "连接戒指")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "wave.3.right.circle.fill")
                            .font(.system(size: 36)).foregroundStyle(Palette.spice)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(link.name ?? "RG101").font(.headline)
                            Text(link.phase.rawValue).font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        if link.phase == .receiving {
                            Circle().fill(.green).frame(width: 10, height: 10)
                        } else if link.phase != .idle {
                            ProgressView().controlSize(.small)
                        }
                    }
                    if let notice = link.notice {
                        Text(notice).font(.callout).foregroundStyle(Palette.spice)
                    }
                    if link.phase == .idle || link.phase == .scanning || link.phase == .waiting {
                        Text("唤醒戒指，保持在附近。若已连接 M5 或其他手机，请先断开。扫描后选择对应的 RR_ 编号。")
                            .font(.callout).foregroundStyle(Palette.muted).lineSpacing(4)
                    }
                    ForEach(link.devices) { device in
                        Button { link.connect(device) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name ?? "未命名的 NUS 设备").font(.headline)
                                    Text("设备尾号 \(device.id.uuidString.suffix(4)) · \(device.rssi) dBm")
                                        .font(.caption).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Palette.spice)
                            }.padding(14).background(Palette.peach, in: RoundedRectangle(cornerRadius: 15))
                        }.buttonStyle(.plain)
                    }
                    if link.stats.latest != nil { telemetry }
                    if link.phase == .awaiting && link.stats.malformed > 0 {
                        Text("已收到 \(link.stats.malformed) 个格式异常的数据包。").font(.callout)
                    }
                    Divider()
                    Label("仅在此页前台读取。关闭即断开，不拍照、不写入日志。", systemImage: "lock")
                        .font(.footnote).foregroundStyle(Palette.muted)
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
        case .idle: link.stats.latest == nil && link.devices.isEmpty ? "扫描附近戒指" : "重新扫描"
        case .waiting, .scanning: "停止扫描"
        case .stopping: "正在断开…"
        case .receiving, .awaiting: "停止采集并断开"
        default: "取消连接"
        }
    }

    @ViewBuilder private var telemetry: some View {
        if let reading = link.stats.latest {
            VStack(alignment: .leading, spacing: 12) {
                Text(link.phase == .receiving ? "实时读数" : "最后一次读数").font(.headline)
                let a = reading.metersPerSecondSquared
                axes("加速度 · m/s²", values: [a.x, a.y, a.z].map { String(format: "%.2f", $0) })
                let g = reading.gyro
                axes("角速度 · 原始值", values: [g.x, g.y, g.z].map { String($0) })
            }
            .padding(16).background(Palette.peach, in: RoundedRectangle(cornerRadius: 16))
            VStack(spacing: 9) {
                LabeledContent("收到的数据", value: "\(link.stats.packets) 包 · \(link.stats.rawCount) 点")
                LabeledContent("实测采样率", value: link.stats.rate.map { String(format: "%.1f Hz", $0) } ?? "等待数据")
                LabeledContent("中断 / 异常包", value: "\(link.stats.interruptions) / \(link.stats.malformed)")
            }.font(.subheadline).monospacedDigit()
            VStack(alignment: .leading, spacing: 8) {
                Text("进食识别").font(.headline)
                if let issue = link.inferenceIssue {
                    Text(issue)
                } else {
                    if link.detected {
                        Label("本次已检测到进食候选", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.spice)
                    }
                    if let score = link.score {
                        Text(String(format: "最近得分 %.3f", score)).monospacedDigit()
                    } else if link.phase == .receiving {
                        ProgressView(value: Double(min(link.stats.continuous, 1024)), total: 1024)
                        Text("模型已收到 \(min(link.stats.continuous, 1024)) / 1024 点，连续采集约 20.5 秒后首次评分。")
                    } else {
                        Text("本次没有可用评分。")
                    }
                }
            }.font(.footnote)
        }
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
