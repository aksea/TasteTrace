import SwiftUI

struct EnergyHeader: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    var summary = false

    private var backTitle: String {
        if summary { return flow.path.dropLast().last == .daily ? "每日热量" : "今日" }
        return flow.isDemo ? "演示日志" : "主页"
    }

    var body: some View {
        HStack(spacing: 18) {
            Text("TasteTrace").tasteFont(19, .bold)
            Spacer(minLength: 0)
            Button {
                if summary && flow.path.dropLast().last == .daily {
                    flow.back()
                } else if summary {
                    model.day = .now
                    flow.path = [.journal, .daily]
                } else if flow.isDemo {
                    flow.journal()
                } else {
                    flow.home()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").tasteFont(10, .semibold)
                    Text(backTitle)
                }
                .frame(minWidth: 52, minHeight: 44).contentShape(Rectangle())
            }
            if !summary {
                Button { flow.push(.summary) } label: {
                    Text("汇总").frame(minWidth: 76, minHeight: 32)
                        .background(Palette.light, in: RoundedRectangle(cornerRadius: 12))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }.tasteFont(14, .medium).foregroundStyle(Palette.green)
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

struct DailyEnergy: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var weekEnd: Date?
    private let cal = Calendar.current

    var body: some View {
        let meals = model.meals.on(model.day)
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
                Button { flow.push(.calendar) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("每日热量").tasteFont(28, .bold)
                        Text(model.day.dayLabel + (today ? "   ·   今天" : ""))
                            .tasteFont(14, .medium).foregroundStyle(Palette.muted)
                    }
                    .frame(minHeight: 54, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint("选择日期")
                week(days).padding(.top, 6)
                HStack(spacing: 6) {
                    Text("圆环：食物类别热量构成").tasteFont(11).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    FoodLegend().frame(maxWidth: 150)
                }.lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.top, 6).padding(.bottom, 18)
                progressCard(day)
                if !flow.isDemo {
                    Button { flow.push(.add) } label: {
                        Label("记录一餐", systemImage: "plus")
                    }.buttonStyle(FilledAction()).padding(.top, 20)
                }
                HStack {
                    Text(today ? "今天的记录" : "当日记录").tasteFont(18, .bold)
                    Spacer()
                    if !meals.isEmpty {
                        Button { flow.push(.breakdown(nil)) } label: {
                            Text("查看明细  ›").tasteFont(13, .medium).foregroundStyle(Palette.green)
                                .frame(minWidth: 88, minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }.frame(minHeight: 44).padding(.top, 6)
                if meals.isEmpty {
                    Text("这一天没有记录").tasteFont(14).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 76).card(16, shadow: false)
                } else {
                    ForEach(meals) { meal in
                        mealRow(meal).padding(.bottom, 10)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
        }.padding(.horizontal, -14).scrollIndicators(.hidden).pageLayout()
    }

    private var endDate: Date {
        let start = cal.startOfDay(for: model.day)
        let near = cal.date(byAdding: .day, value: 6, to: start) ?? start
        return max(start, min(near, .now))
    }

    private func week(_ days: [DayTotal]) -> some View {
        HStack(spacing: 5) {
            ForEach(days) { day in
                let selected = cal.isDate(day.date, inSameDayAs: model.day)
                Button {
                    weekEnd = days.last?.date
                    model.day = day.date
                } label: {
                    VStack(spacing: 6) {
                        FoodRing(intake: day.intake, recorded: day.mealCount > 0, lineWidth: 4)
                            .frame(width: 34, height: 34)
                        Text(String(cal.component(.day, from: day.date)))
                            .tasteFont(13, selected ? .bold : .medium)
                            .foregroundStyle(selected ? Palette.green : Palette.ink)
                    }.padding(.top, 4).padding(.bottom, 10)
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .background(selected ? Palette.light : .clear, in: RoundedRectangle(cornerRadius: 14))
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
        let pending = known && day?.pending == true
        let ratio = Double(kcal) / Double(model.goal)
        let remaining = model.goal - kcal
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(cal.isDateInToday(model.day) ? "今日摄入" : "当日摄入").tasteFont(16, .bold)
                Spacer()
                Text(model.usesDefaultGoal ? "默认目标  ·  可调整" : "我的目标")
                    .tasteFont(12, .medium).foregroundStyle(Palette.muted)
            }.frame(minHeight: 20).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(Color(rgb: 0xEBEEE9), lineWidth: 11)
                    Circle().inset(by: 5.5).trim(from: 0, to: min(ratio, 1))
                        .stroke(Palette.progress, lineWidth: 11).rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text(known ? String(kcal) : "—").tasteFont(38, .bold)
                        Text(pending ? "kcal 已填写" : known ? "kcal 已摄入" : "暂无热量").tasteFont(12, .medium).foregroundStyle(Palette.muted)
                    }.lineLimit(1).minimumScaleFactor(0.4).padding(15)
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 140)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 22) {
                    value("每日目标", model.goal.formatted() + " kcal")
                    value(remaining < 0 ? "超出目标" : "距离目标还差",
                          known && !pending ? abs(remaining).formatted() + " kcal" : "—", accent: true)
                }.frame(maxWidth: 139, alignment: .leading).padding(.bottom, 10)
            }
            .padding(.leading, 2).frame(minHeight: 140)
            .padding(.top, 15).padding(.bottom, 16)
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack {
                Text(pending ? "部分热量待填写" : known ? "已完成目标的 \(Int((ratio * 100).rounded()))%" : "还没有填写热量")
                    .tasteFont(13, .medium)
                Spacer(minLength: 4)
                Button { flow.push(.goal) } label: {
                    Text("调整目标  ›").tasteFont(14, .medium).foregroundStyle(Palette.green)
                        .frame(minWidth: 112, minHeight: 44).contentShape(Rectangle())
                }
            }.lineLimit(1).minimumScaleFactor(0.7)
        }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 20).card(22)
    }

    private func value(_ title: String, _ number: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).tasteFont(13, .medium).foregroundStyle(Palette.muted)
            Text(number).tasteFont(19, .bold).foregroundStyle(accent ? Palette.green : Palette.ink)
        }.lineLimit(1).minimumScaleFactor(0.64)
    }

    private func mealRow(_ meal: Meal) -> some View {
        let info = model.intake(meal)
        return Button { flow.push(info.hasValue ? .breakdown(meal) : .analysis(meal)) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(meal.date.mealName + "   ·   " + meal.date.clock).tasteFont(15, .bold)
                    Text(info.foods.isEmpty ? "查看分析" : info.names())
                        .tasteFont(12).foregroundStyle(Palette.muted).lineLimit(2)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(info.hasValue ? "\(info.kcal) kcal" : "待核对")
                    .tasteFont(14, .bold).foregroundStyle(Palette.green)
                    .lineLimit(1).minimumScaleFactor(0.68).frame(minWidth: 78)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 76)
                .card(16, shadow: false)
        }
    }
}
