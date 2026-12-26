import SwiftUI

struct EnergyHeader: View {
    @Environment(JournalFlow.self) private var flow
    var summary = false
    var body: some View {
        HStack(spacing: 14) {
            Text("TasteTrace").tasteFont(19, .bold)
            Spacer(minLength: 0)
            if summary {
                Button { flow.back() } label: {
                    Label(flow.path.dropLast().last == .daily ? "每日热量" : "日志", systemImage: "chevron.left")
                        .frame(minHeight: 44)
                }
            } else {
                Button { flow.journal() } label: {
                    Label("日志", systemImage: "chevron.left").frame(minHeight: 44)
                }
                Button { flow.push(.summary) } label: {
                    Text("汇总").padding(.horizontal, 20).frame(minHeight: 32)
                        .background(Palette.light, in: RoundedRectangle(cornerRadius: 11))
                        .frame(minHeight: 44)
                }
            }
        }.tasteFont(14, .medium).foregroundStyle(Palette.green)
    }
}

struct DailyEnergy: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var weekEnd: Date?
    private let cal = Calendar.current

    var body: some View {
        let meals = model.visibleMeals.on(model.day)
        let anchor = weekEnd.flatMap { end -> Date? in
            let distance = cal.dateComponents([.day], from: cal.startOfDay(for: model.day), to: cal.startOfDay(for: end)).day ?? -1
            return (0..<7).contains(distance) ? end : nil
        }
        let days = model.history(ending: anchor ?? endDate, count: 7).days
        let day = days.first(where: { cal.isDate($0.date, inSameDayAs: model.day) })
        let today = cal.isDateInToday(model.day)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                EnergyHeader()
                Text("每日热量").tasteFont(28, .bold)
                Button { flow.push(.calendar) } label: {
                    HStack(spacing: 6) {
                        Text(model.day.dayLabel + (today ? "  ·  今天" : "") + (model.isDemo ? "  ·  示例" : ""))
                        Image(systemName: "chevron.down").font(.caption2)
                    }.tasteFont(14).foregroundStyle(Palette.muted).frame(minHeight: 32)
                }
                week(days)
                FoodLegend().padding(.vertical, 12)
                progressCard(day)
                Button {
                    if model.isDemo { flow.sheet = .demo } else { flow.push(.add) }
                } label: {
                    Label(model.isDemo ? "模拟拍摄" : "记录一餐", systemImage: model.isDemo ? "play.fill" : "plus")
                }.buttonStyle(FilledAction()).padding(.top, 20)
                HStack {
                    Text(today ? "今天的记录" : "当日记录").tasteFont(18, .bold)
                    Spacer()
                    Button { flow.push(.breakdown(nil)) } label: {
                        Text("查看明细").tasteFont(13, .medium).foregroundStyle(Palette.green).frame(minHeight: 44)
                    }.disabled(meals.isEmpty)
                }.padding(.top, 8)
                if meals.isEmpty {
                    Text("这一天没有记录").tasteFont(14).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 72).card(16, shadow: false)
                } else {
                    ForEach(meals) { meal in
                        mealRow(meal).padding(.bottom, 10)
                    }
                }
                Text(model.isDemo ? "示例热量仅用于演示。" : "仅统计已填写的热量，未填写的餐次不计入总量。")
                    .tasteFont(12).foregroundStyle(Palette.muted).padding(.vertical, 16)
            }
            .padding(.horizontal, 14)
        }.padding(.horizontal, -14).pageLayout()
    }

    private var endDate: Date {
        let start = cal.startOfDay(for: model.day)
        let near = cal.date(byAdding: .day, value: 6, to: start) ?? start
        return max(start, min(near, .now))
    }

    private func week(_ days: [DayTotal]) -> some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                let selected = cal.isDate(day.date, inSameDayAs: model.day)
                Button {
                    weekEnd = days.last?.date
                    model.day = day.date
                } label: {
                    VStack(spacing: 5) {
                        FoodRing(intake: day.intake, recorded: day.mealCount > 0).frame(width: 34, height: 34)
                        Text(String(cal.component(.day, from: day.date))).tasteFont(13, selected ? .bold : .medium)
                    }.frame(maxWidth: .infinity, minHeight: 66)
                        .background(selected ? Palette.light : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(day.date.dayLabel + "，\(day.mealCount) 条记录")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func progressCard(_ day: DayTotal?) -> some View {
        let kcal = day?.intake.kcal ?? 0
        let known = day?.intake.hasValue == true
        let ratio = Double(kcal) / Double(model.goal)
        let remaining = model.goal - kcal
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(cal.isDateInToday(model.day) ? "今日摄入" : "当日摄入").tasteFont(16, .bold)
                Spacer()
                Text(model.usesExampleGoal ? "示例目标 · 可调整" : "我的目标").tasteFont(12).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 14) {
                ZStack {
                    Circle().strokeBorder(Palette.line.opacity(0.65), lineWidth: 11)
                    Circle().inset(by: 5.5).trim(from: 0, to: min(ratio, 1))
                        .stroke(FoodGroup.vegetables.color, lineWidth: 11).rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text(known ? String(kcal) : "—").tasteFont(38, .bold)
                        Text(known ? "kcal 已摄入" : "暂无热量").tasteFont(12).foregroundStyle(Palette.muted)
                    }.lineLimit(1).minimumScaleFactor(0.5).padding(16)
                }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 140)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 18) {
                    value("每日目标", model.goal.formatted() + " kcal")
                    value(remaining < 0 ? "超出目标" : "距离目标还差",
                          known ? abs(remaining).formatted() + " kcal" : "—", accent: true)
                }.frame(maxWidth: 140, alignment: .leading)
            }.frame(minHeight: 124, maxHeight: 144)
            Divider()
            HStack {
                Text(known ? "已完成目标的 \(Int((ratio * 100).rounded()))%" : "还没有填写热量")
                    .tasteFont(13)
                Spacer()
                Button { flow.push(.goal) } label: {
                    Text("调整目标  ›").tasteFont(14, .medium).foregroundStyle(Palette.green).frame(minHeight: 40)
                }
            }
        }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8).card()
    }

    private func value(_ title: String, _ number: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).tasteFont(13).foregroundStyle(Palette.muted)
            Text(number).tasteFont(19, .bold).foregroundStyle(accent ? Palette.green : Palette.ink)
        }.lineLimit(1).minimumScaleFactor(0.64)
    }

    private func mealRow(_ meal: Meal) -> some View {
        let info = model.intake(meal)
        return Button { flow.push(.breakdown(meal)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Text(meal.date.mealName + "  ·  " + meal.date.clock).tasteFont(15, .bold)
                    Text(info.foods.isEmpty ? "补充食物与热量" : info.names())
                        .tasteFont(12).foregroundStyle(Palette.muted).lineLimit(2)
                }.multilineTextAlignment(.leading)
                Spacer()
                Text(info.hasValue ? "\(info.kcal) kcal" : "待填写")
                    .tasteFont(14, .semibold).foregroundStyle(Palette.green)
            }.padding(16).frame(minHeight: 76).card(16, shadow: false)
        }
    }
}
