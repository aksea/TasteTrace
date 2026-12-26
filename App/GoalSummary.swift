import SwiftUI
import Charts

struct GoalSummary: View {
    @Environment(JournalFlow.self) private var flow
    @Environment(JournalModel.self) private var model
    @ViewState private var period = 7

    var body: some View {
        let history = model.history(ending: .now, count: period)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                EnergyHeader(summary: true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("每日目标汇总").tasteFont(27, .bold)
                    Text("查看每日摄入与目标的对比").tasteFont(14).foregroundStyle(Palette.muted)
                }
                HStack(spacing: 10) {
                    ForEach([7, 14, 30], id: \.self) { count in
                        Button { period = count } label: {
                            Text("\(count)天").tasteFont(15, .medium)
                                .frame(minWidth: 72, minHeight: 38)
                                .foregroundStyle(period == count ? .white : Palette.ink)
                                .background(period == count ? Palette.green : .white, in: Capsule())
                                .frame(minHeight: 44)
                        }.accessibilityAddTraits(period == count ? .isSelected : [])
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        stat("日均摄入", history.mean?.formatted(), size: 30)
                        Spacer(minLength: 4)
                        stat("\(period)日总计", history.recorded.isEmpty ? nil : history.sum.formatted(), size: 15)
                    }
                    if let first = history.days.first, let last = history.days.last {
                        Text(first.date.dayLabel + " — " + last.date.dayLabel + (model.isDemo ? "  ·  示例" : ""))
                            .tasteFont(12).foregroundStyle(Palette.muted)
                    }
                    chart(history).padding(.vertical, 12)
                    Text(history.recorded.isEmpty ? "这段时间还没有填写热量。" :
                         "已填写 \(history.recorded.count) 天，日均值按有热量记录的天数计算。")
                        .tasteFont(12).foregroundStyle(Palette.muted)
                }.padding(20).card()
                HStack {
                    stat("今日摄入", history.days.last.flatMap { $0.intake.hasValue ? $0.intake.kcal.formatted() : nil }, size: 20)
                    Spacer()
                    Button { flow.push(.goal) } label: {
                        Text("每日目标 " + model.goal.formatted() + " kcal  ›")
                            .tasteFont(14, .medium).foregroundStyle(Palette.green).frame(minHeight: 44)
                    }
                }.padding(16).card(18, shadow: false)
                Text("热量为估算值，实际以食物及份量为准。")
                    .tasteFont(12).foregroundStyle(Palette.muted)
            }.padding(.horizontal, 14).padding(.bottom, 16)
        }.padding(.horizontal, -14).pageLayout()
    }

    private func stat(_ label: String, _ number: String?, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).tasteFont(13).foregroundStyle(Palette.muted)
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(number ?? "—").tasteFont(size, .bold)
                Text("kcal").tasteFont(13, .medium).foregroundStyle(Palette.muted)
            }.lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private func chart(_ history: History) -> some View {
        let top = max(model.goal, history.days.map { $0.intake.kcal }.max() ?? 0)
        let step = period == 7 ? 1 : period == 14 ? 2 : 5
        let ticks = Array(stride(from: period - 1, through: 0, by: -step).reversed())
        return GeometryReader { proxy in
            Chart {
                ForEach(Array(history.days.enumerated()), id: \.element.id) { index, day in
                    BarMark(x: .value("日期", index), y: .value("热量", day.intake.kcal),
                            width: .fixed(max(1, (proxy.size.width - 42) / CGFloat(period) * 0.60)))
                        .cornerRadius(period == 7 ? 5 : 2)
                        .foregroundStyle(Palette.green.opacity(index == period - 1 ? 0.46 : 0.78))
                        .accessibilityLabel(day.date.dayLabel)
                        .accessibilityValue(day.intake.hasValue ? "\(day.intake.kcal) 千卡" : "未填写")
                }
                RuleMark(y: .value("每日目标", model.goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .foregroundStyle(Palette.muted.opacity(0.6))
                    .annotation(position: .top, alignment: .leading) {
                        Text("目标 " + model.goal.formatted()).tasteFont(11).foregroundStyle(Palette.muted)
                    }
            }
            .chartXScale(domain: -0.5...(Double(period) - 0.5))
            .chartYScale(domain: 0...Double(top) * 1.22)
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    if let i = value.as(Int.self), history.days.indices.contains(i) {
                        AxisValueLabel(centered: false, anchor: .top) {
                            let date = history.days[i].date
                            Text(period == 7 ? String(Calendar.current.component(.day, from: date)) : date.shortDate.replacingOccurrences(of: "-", with: "/"))
                                .font(.system(size: 10))
                        }
                    }
                }
            }
        }.frame(height: 196)
    }
}

struct GoalEditor: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var draft: String

    init(value: Int) { _draft = State(initialValue: String(value)) }
    private var valid: Bool { Int(draft).map { (1...99999).contains($0) } == true }
    var body: some View {
        VStack(spacing: 20) {
            BackHeading(title: "设置每日目标", done: "取消")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("设置每天希望参考的热量目标").tasteFont(14).foregroundStyle(Palette.muted)
                    VStack(alignment: .leading, spacing: 14) {
                        Text("每日热量目标").tasteFont(14).foregroundStyle(Palette.muted)
                        HStack(alignment: .lastTextBaseline, spacing: 12) {
                            TextField("每日热量目标", text: $draft).textFieldStyle(.plain)
                                .tasteFont(36, .bold).frame(maxWidth: 166)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .onSubmit { if valid { save() } }
                            Text("kcal").tasteFont(15).foregroundStyle(Palette.muted)
                        }
                    }.padding(20).frame(maxWidth: .infinity, minHeight: 132, alignment: .leading).card(shadow: false)
                    Text(!valid ? "请输入 1 至 99999 之间的整数。" : model.isDemo ? "演示目标仅在演示日志中生效。" : "目标仅保存在本机，可随时调整。")
                        .tasteFont(13).foregroundStyle(valid ? Palette.muted : .red)
                }
            }
            Button("完成") { save() }.buttonStyle(FilledAction()).disabled(!valid)
        }.pageLayout()
    }

    private func save() {
        guard let value = Int(draft), valid else { return }
        do { try model.saveGoal(value); flow.back() }
        catch { model.problem = error.localizedDescription }
    }
}
