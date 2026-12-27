import SwiftUI
import Charts

struct GoalSummary: View {
    @Environment(JournalFlow.self) private var flow
    @Environment(JournalModel.self) private var model
    @ViewState private var period = 7
    private var numberStyle: IntegerFormatStyle<Int> { .number.locale(AppLanguage.current.locale) }

    var body: some View {
        let history = model.history(ending: .now, count: period)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                EnergyHeader(summary: true)
                Text(tr("每日目标汇总", "Goal summary")).tasteFont(27, .bold).padding(.top, 13)
                Text(tr("查看每日摄入与目标的对比", "Daily intake compared with your goal")).tasteFont(14).foregroundStyle(Palette.muted)
                    .padding(.top, 11)
                HStack(spacing: 10) {
                    ForEach([7, 14, 30], id: \.self) { count in
                        Button { period = count } label: {
                            Text(tr("\(count)天", "\(count) days")).tasteFont(15, .medium)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: count == 7 ? 72 : 76, minHeight: 38)
                                .foregroundStyle(period == count ? .white : Palette.ink)
                                .background(period == count ? Palette.green : .white, in: Capsule())
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }.accessibilityAddTraits(period == count ? .isSelected : [])
                    }
                }.padding(.vertical, 18)
                summary(history)
                HStack(spacing: 6) {
                    let today = history.days.last.flatMap { $0.intake.hasValue ? $0.intake.kcal.formatted(numberStyle) : nil }
                    stat(tr("今日摄入", "Today’s intake"), today, size: 20)
                    Spacer(minLength: 0)
                    Button { flow.push(.goal) } label: {
                        Text(tr("每日目标 ", "Daily goal ") + model.goal.formatted(numberStyle) + " kcal")
                            .tasteFont(14, .medium).foregroundStyle(Palette.green)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: 180, minHeight: 44).contentShape(Rectangle())
                    }.accessibilityHint(tr("调整目标", "Edit goal"))
                }.padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(minHeight: 88).card(18, shadow: false).padding(.top, 20)
            }.padding(.horizontal, 14).padding(.bottom, 16)
        }.padding(.horizontal, -14).scrollIndicators(.hidden).pageLayout()
    }

    private func summary(_ history: History) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("日均摄入", "Daily average")).tasteFont(13, .medium).foregroundStyle(Palette.muted)
                    HStack(alignment: .lastTextBaseline, spacing: 14) {
                        Text(history.mean?.formatted(numberStyle) ?? "—").tasteFont(32, .bold)
                        Text("kcal").tasteFont(13, .medium).foregroundStyle(Palette.muted)
                    }.lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                stat(tr("\(period)日总计", "\(period)-day total"),
                     history.recorded.isEmpty ? nil : history.sum.formatted(numberStyle), size: 15)
                    .frame(minWidth: 95, alignment: .leading).padding(.top, 2)
            }
            if let first = history.days.first, let last = history.days.last {
                Text(first.date.dayLabel + " — " + last.date.dayLabel)
                    .tasteFont(12).foregroundStyle(Palette.muted).padding(.top, 14)
            }
            chart(history).padding(.top, 24)
            HStack(spacing: 20) {
                if period == 7, let month = history.days.first?.date,
                   Calendar.current.isDate(month, equalTo: .now, toGranularity: .month) {
                    Text(month.formatted(.dateTime.month(.abbreviated).locale(AppLanguage.current.locale)))
                        .fixedSize()
                }
                let count = history.recorded.count
                Text(count == 0 ? tr("这段时间还没有填写热量", "No calories logged in this period")
                     : tr("已记录 \(count) 天  ·  日均按有热量的天数计算",
                          "Average based on \(count) \(count == 1 ? "day" : "days") with calories logged"))
            }.tasteFont(11).foregroundStyle(Palette.muted).padding(.top, 12)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 30)
        .frame(minHeight: 390, alignment: .top)
        .card(22)
    }

    private func stat(_ label: String, _ number: String?, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).tasteFont(13, .medium).foregroundStyle(Palette.muted)
            Text((number ?? "—") + " kcal").tasteFont(size, .bold)
        }.lineLimit(1).minimumScaleFactor(0.6)
    }

    private func chart(_ history: History) -> some View {
        // Leave room above the goal for its label and round the two grid intervals.
        let peak = max(Double(model.goal) * 1.1, Double(history.days.map { $0.intake.kcal }.max() ?? 0) * 1.03)
        let unit = max(1, pow(10.0, floor(log10(peak)) - 1))
        let step = Int(ceil(peak / (2 * unit)) * unit)
        let interval = period == 7 ? 1 : period == 14 ? 2 : 5
        let ticks = Array(stride(from: 0, to: period - (period == 14 ? 2 : 1), by: interval)) + [period - 1]
        let goalColor = Color(rgb: 0xB28D71)
        return GeometryReader { proxy in
            Chart {
                ForEach(Array(history.days.enumerated()), id: \.element.id) { index, day in
                    BarMark(x: .value(tr("日期", "Date"), index), y: .value(tr("热量", "Calories"), day.intake.kcal),
                            width: .fixed(max(1, (proxy.size.width - 32) / CGFloat(period) * 0.56)))
                        .cornerRadius(period == 7 ? 6 : period == 14 ? 4 : 3)
                        .foregroundStyle(index == period - 1 ? Color(rgb: 0x93B29B) : Palette.progress)
                        .accessibilityLabel(day.date.dayLabel)
                        .accessibilityValue(day.intake.hasValue
                            ? tr("\(day.intake.kcal) 千卡", "\(day.intake.kcal) calories")
                            : tr("未填写", "Not logged"))
                }
                RuleMark(y: .value(tr("每日目标", "Daily goal"), model.goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .foregroundStyle(goalColor.opacity(0.55))
                    .annotation(position: .top, alignment: .leading, spacing: 3) {
                        Text(tr("目标 ", "Goal ") + model.goal.formatted(numberStyle)).tasteFont(10)
                            .foregroundStyle(goalColor).padding(.horizontal, 4)
                            .background(.white.opacity(0.94))
                    }
            }
            .chartXScale(domain: -0.5...(Double(period) - 0.5), range: .plotDimension(padding: 0))
            .chartYScale(domain: 0...(2 * step), range: .plotDimension(padding: 0))
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, step, step * 2]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                    if let number = value.as(Int.self) {
                        AxisValueLabel {
                            Text(number.formatted(numberStyle)).font(.system(size: 10)).foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    if let i = value.as(Int.self), history.days.indices.contains(i) {
                        AxisValueLabel(centered: false, anchor: .top) {
                            Text(tick(history.days[i].date)).font(.system(size: 10))
                                .foregroundStyle(Palette.muted).fixedSize()
                        }
                    }
                }
            }
        }.frame(height: 196)
    }

    private func tick(_ date: Date) -> String {
        let calendar = Calendar.current
        let day = calendar.component(.day, from: date)
        return period == 7 ? String(day) : "\(calendar.component(.month, from: date))/\(day)"
    }
}

struct GoalEditor: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var draft: String
    @FocusState private var editing: Bool

    init(value: Int) { _draft = State(initialValue: String(value)) }
    private var valid: Bool { Int(draft).map { (1...99999).contains($0) } == true }

    var body: some View {
        VStack(spacing: 20) {
            BackHeading(title: tr("设置每日目标", "Set daily goal"), done: tr("取消", "Cancel"))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("设置每天希望参考的热量目标", "Choose your daily calorie target.")).tasteFont(14).foregroundStyle(Palette.muted)
                        .padding(.top, 12).padding(.bottom, 27)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("每日热量目标", "Daily calorie goal")).tasteFont(14, .medium).foregroundStyle(Palette.muted)
                        HStack(alignment: .lastTextBaseline, spacing: 12) {
                            TextField("—", text: Binding(
                                get: { editing ? draft : Int(draft)?.formatted(.number.locale(AppLanguage.current.locale)) ?? draft },
                                set: { draft = $0 }
                            ))
                            .accessibilityLabel(tr("每日热量目标", "Daily calorie goal"))
                            .focused($editing).textFieldStyle(.plain)
                            .tasteFont(36, .bold).frame(maxWidth: 128)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .onSubmit { if valid { save() } }
                            Text("kcal").tasteFont(15, .medium).foregroundStyle(Palette.muted)
                        }
                    }.padding(20).frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                        .card(shadow: false).contentShape(Rectangle()).onTapGesture { editing = true }
                    if !valid {
                        Text(tr("请输入 1 至 99999 之间的整数。", "Enter a whole number from 1 to 99,999."))
                            .tasteFont(13).foregroundStyle(.red).padding(.top, 20)
                    }
                }
            }
            Button(tr("完成", "Done")) { save() }.buttonStyle(FilledAction()).disabled(!valid)
        }.pageLayout()
    }

    private func save() {
        guard let value = Int(draft), valid else { return }
        do { try model.saveGoal(value); flow.back() }
        catch { model.problem = tr("无法保存每日目标。", "Couldn’t save the daily goal.") }
    }
}
