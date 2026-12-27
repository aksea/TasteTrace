import SwiftUI

extension DayTotal {
    @MainActor var calendarLabel: String {
        tr("\(date.dayLabel)，\(mealCount) 条记录",
           "\(date.dayLabel), \(mealCount) \(mealCount == 1 ? "meal" : "meals")")
    }
}

struct FoodRing: View {
    let intake: Intake
    let recorded: Bool
    var lineWidth: CGFloat = 2.5
    var body: some View {
        ZStack {
            Circle().strokeBorder(recorded ? Palette.green.opacity(0.55) : Palette.line, lineWidth: lineWidth)
            if intake.kcal > 0 {
                let scale = Double(intake.kcal)
                ForEach(FoodGroup.allCases) { group in
                    let preceding = FoodGroup.allCases.prefix { $0 != group }.map { intake.energy($0) }.reduce(0,+)
                    Circle().inset(by: lineWidth / 2)
                        .trim(from: Double(preceding) / scale, to: Double(preceding + intake.energy(group)) / scale)
                        .stroke(group.color, lineWidth: lineWidth).rotationEffect(.degrees(-90))
                }
            }
        }.accessibilityHidden(true)
    }
}

struct FoodLegend: View {
    var showBlank = false
    var body: some View {
        HStack(spacing: showBlank ? 10 : 2) {
            ForEach(FoodGroup.allCases) { group in
                let protein = showBlank ? tr("蛋白质类", "Protein") : tr("蛋白", "Protein")
                key(group == .protein ? protein : group.title, group.color)
            }
            if showBlank { key(tr("暂无记录", "No meals"), Palette.line) }
        }.tasteFont(11).foregroundStyle(Palette.muted)
            .minimumScaleFactor(0.82)
            .frame(maxWidth: showBlank ? 320 : .infinity, alignment: .leading)
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name).lineLimit(1)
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
            PanelHeading(title: tr("选择日期", "Choose date")) { flow.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 0) {
                        Text(month.formatted(.dateTime.locale(AppLanguage.current.locale).year().month(.wide)))
                            .tasteFont(19, .bold).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer()
                        move(-1)
                        move(1).disabled(calendar.isDate(month, equalTo: flow.lastDay(in: model), toGranularity: .month))
                    }.padding(.leading, 12).padding(.trailing, 6).padding(.top, 16)
                    monthView.padding(.leading, 4).padding(.trailing, 22)
                    Text(tr("圆环 · 食物类别热量构成", "Calories by food group"))
                        .tasteFont(12).foregroundStyle(Palette.muted).padding(.top, 18)
                    FoodLegend(showBlank: true)
                }.padding(.bottom, 12)
            }
            HStack(spacing: 28) {
                Button(tr("今天", "Today")) {
                    selected = .now
                    month = calendar.dateInterval(of: .month, for: selected)?.start ?? selected
                }.tasteFont(16, .medium).foregroundStyle(Palette.green).frame(minWidth: 64, minHeight: 44)
                Button(flow.choosingEnergyDate ? tr("查看热量", "View calories") : tr("查看记录", "View journal")) {
                    flow.selectDay(selected, model: model)
                }.buttonStyle(FilledAction())
                    .accessibilityValue(selected.dayLabel)
            }.padding(.bottom, 20)
        }.pageLayout()
    }

    private var monthView: some View {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let end = calendar.date(byAdding: .day, value: count - 1, to: month) ?? month
        let days = model.history(ending: end, count: count).days
        let latest = flow.lastDay(in: model)
        let offset = calendar.component(.weekday, from: month) - 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach([tr("日", "Sun"), tr("一", "Mon"), tr("二", "Tue"), tr("三", "Wed"),
                     tr("四", "Thu"), tr("五", "Fri"), tr("六", "Sat")], id: \.self) {
                Text($0).tasteFont(13, .medium).foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 23)
            }
            ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(days) { day in
                let future = day.date > latest
                let chosen = calendar.isDate(day.date, inSameDayAs: selected)
                Button { selected = day.date } label: {
                    ZStack {
                        if chosen { Circle().fill(Palette.light) }
                        FoodRing(intake: day.intake, recorded: day.mealCount > 0)
                        Text(String(calendar.component(.day, from: day.date)))
                            .tasteFont(15, .medium).lineLimit(1).minimumScaleFactor(0.58)
                            .foregroundStyle(chosen ? Palette.green : (future ? Palette.muted.opacity(0.55) : Palette.ink))
                    }.frame(width: 36, height: 36)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.disabled(future)
                    .accessibilityLabel(day.calendarLabel)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    private func move(_ delta: Int) -> some View {
        Button {
            if let next = calendar.date(byAdding: .month, value: delta, to: month) {
                month = next
                let proposed = calendar.date(byAdding: .month, value: delta, to: selected) ?? next
                selected = min(proposed, flow.lastDay(in: model))
            }
        } label: {
            Image(systemName: delta > 0 ? "chevron.right" : "chevron.left").tasteFont(14, .medium)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.foregroundStyle(Palette.green).accessibilityLabel(delta > 0 ? tr("下个月", "Next month") : tr("上个月", "Previous month"))
    }
}
