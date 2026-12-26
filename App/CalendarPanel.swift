import SwiftUI

struct FoodRing: View {
    let intake: Intake
    let recorded: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(recorded ? Palette.green.opacity(0.55) : Palette.line, lineWidth: 2.5)
            if intake.kcal > 0 {
                let scale = Double(intake.kcal)
                ForEach(FoodGroup.allCases) { group in
                    let preceding = FoodGroup.allCases.prefix { $0 != group }.map { intake.energy($0) }.reduce(0,+)
                    Circle().inset(by: 1.25)
                        .trim(from: Double(preceding) / scale, to: Double(preceding + intake.energy(group)) / scale)
                        .stroke(group.color, lineWidth: 2.5).rotationEffect(.degrees(-90))
                }
            }
        }.accessibilityHidden(true)
    }
}

struct FoodLegend: View {
    var showBlank = false
    var body: some View {
        HStack(spacing: 10) {
            ForEach(FoodGroup.allCases) { group in
                key(group.rawValue, group.color)
            }
            if showBlank { key("暂无记录", Palette.line) }
        }.tasteFont(11).foregroundStyle(Palette.muted).minimumScaleFactor(0.76)
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CalendarPanel: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var selected: Date
    @ViewState private var month: Date
    private let calendar = Calendar.current

    init(day: Date) {
        _selected = State(initialValue: day)
        _month = State(initialValue: Calendar.current.dateInterval(of: .month, for: day)?.start ?? day)
    }

    var body: some View {
        VStack(spacing: 16) {
            PanelHeading(title: "选择日期") { flow.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 0) {
                        Text(month.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).year().month(.wide)))
                            .tasteFont(19, .bold)
                        Spacer()
                        move(-1)
                        move(1).disabled(!model.isDemo && calendar.isDate(month, equalTo: .now, toGranularity: .month))
                    }.padding(.top, 12)
                    monthView
                    Text("圆环显示食物热量占比，纯绿圈表示已记录照片。")
                        .tasteFont(12).foregroundStyle(Palette.muted).padding(.top, 18)
                    FoodLegend(showBlank: true)
                    Text("已选 " + selected.dayLabel).tasteFont(13).foregroundStyle(Palette.green)
                }.padding(.horizontal, 2)
            }
            HStack(spacing: 16) {
                Button("今天") {
                    selected = .now
                    month = calendar.dateInterval(of: .month, for: selected)?.start ?? selected
                }.tasteFont(16, .medium).foregroundStyle(Palette.green).frame(minWidth: 66, minHeight: 44)
                Button("查看记录") {
                    model.day = selected
                    flow.journal()
                }.buttonStyle(FilledAction())
            }
        }.pageLayout()
    }

    private var monthView: some View {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let end = calendar.date(byAdding: .day, value: count - 1, to: month) ?? month
        let days = model.history(ending: end, count: count).days
        let offset = calendar.component(.weekday, from: month) - 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(["日","一","二","三","四","五","六"], id: \.self) {
                Text($0).tasteFont(13, .medium).foregroundStyle(Palette.muted)
            }
            ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(days) { day in
                let future = !model.isDemo && day.date > .now
                let chosen = calendar.isDate(day.date, inSameDayAs: selected)
                Button { selected = day.date } label: {
                    ZStack {
                        Circle().fill(chosen ? Palette.light : .clear)
                        FoodRing(intake: day.intake, recorded: day.mealCount > 0)
                        Text(String(calendar.component(.day, from: day.date)))
                            .tasteFont(15, chosen ? .bold : .regular).foregroundStyle(chosen ? Palette.green : Palette.ink)
                    }.frame(width: 36, height: 36)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.disabled(future).opacity(future ? 0.48 : 1)
                    .accessibilityLabel(day.date.dayLabel + "，\(day.mealCount) 条记录")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    private func move(_ delta: Int) -> some View {
        Button {
            if let next = calendar.date(byAdding: .month, value: delta, to: month) {
                month = next
                let proposed = calendar.date(byAdding: .month, value: delta, to: selected) ?? next
                selected = model.isDemo ? proposed : min(proposed, .now)
            }
        } label: {
            Image(systemName: delta > 0 ? "chevron.right" : "chevron.left").tasteFont(14, .medium)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(delta > 0 ? "下个月" : "上个月")
    }
}
