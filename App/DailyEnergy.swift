import SwiftUI

struct EnergyHeader: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    var summary = false

    private var backTitle: String {
        if summary { return flow.path.dropLast().last == .daily ? tr("每日热量", "Daily calories") : tr("今日", "Today") }
        return flow.isDemo ? tr("演示日志", "Demo journal") : tr("主页", "Home")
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
                    Text(tr("汇总", "Summary")).frame(minWidth: 76, minHeight: 32)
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
                        Text(tr("每日热量", "Daily calories")).tasteFont(28, .bold)
                        Text(model.day.dayLabel + (today ? tr("   ·   今天", "   ·   Today") : ""))
                            .tasteFont(14, .medium).foregroundStyle(Palette.muted)
                    }
                    .frame(minHeight: 54, alignment: .leading).contentShape(Rectangle())
                }.accessibilityHint(tr("选择日期", "Choose date"))
                week(days).padding(.top, 6)
                HStack(spacing: 6) {
                    Text(tr("圆环：食物类别热量构成", "Calories by group")).tasteFont(11).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    FoodLegend().frame(maxWidth: AppLanguage.current == .english ? 195 : 150)
                }.lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.top, 6).padding(.bottom, 18)
                progressCard(day)
                if !flow.isDemo {
                    Button { flow.push(.add) } label: {
                        Label(tr("记录一餐", "Log a meal"), systemImage: "plus")
                    }.buttonStyle(FilledAction()).padding(.top, 20)
                }
                HStack {
                    Text(today ? tr("今天的记录", "Today’s meals") : tr("当日记录", "Meals")).tasteFont(18, .bold)
                    Spacer()
                    if !meals.isEmpty {
                        Button { flow.push(.breakdown(nil)) } label: {
                            Text(tr("查看明细  ›", "View details  ›")).tasteFont(13, .medium).foregroundStyle(Palette.green)
                                .frame(minWidth: 88, minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }.frame(minHeight: 44).padding(.top, 6)
                if meals.isEmpty {
                    Text(tr("这一天没有记录", "No meals logged for this day")).tasteFont(14).foregroundStyle(Palette.muted)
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
                .accessibilityLabel(day.calendarLabel)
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
        let percent = Int((ratio * 100).rounded())
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(cal.isDateInToday(model.day) ? tr("今日摄入", "Today’s intake") : tr("当日摄入", "Daily intake")).tasteFont(16, .bold)
                Spacer()
                Text(model.usesDefaultGoal ? tr("默认目标  ·  可调整", "Default goal") : tr("我的目标", "My goal"))
                    .tasteFont(12, .medium).foregroundStyle(Palette.muted)
            }.frame(minHeight: 20).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(Color(rgb: 0xEBEEE9), lineWidth: 11)
                    Circle().inset(by: 5.5).trim(from: 0, to: min(ratio, 1))
                        .stroke(Palette.progress, lineWidth: 11).rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text(known ? String(kcal) : "—").tasteFont(38, .bold)
                        Text(pending ? tr("kcal 已填写", "kcal logged")
                             : known ? tr("kcal 已摄入", "kcal consumed") : tr("暂无热量", "No data"))
                            .tasteFont(12, .medium).foregroundStyle(Palette.muted)
                    }.lineLimit(1).minimumScaleFactor(0.4).padding(15)
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 140)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 22) {
                    value(tr("每日目标", "Daily goal"), model.goal.formatted(.number.locale(AppLanguage.current.locale)) + " kcal")
                    value(remaining < 0 ? tr("超出目标", "Over goal") : tr("距离目标还差", "Remaining"),
                          known && !pending ? abs(remaining).formatted(.number.locale(AppLanguage.current.locale)) + " kcal" : "—", accent: true)
                }.frame(maxWidth: 139, alignment: .leading).padding(.bottom, 10)
            }
            .padding(.leading, 2).frame(minHeight: 140)
            .padding(.top, 15).padding(.bottom, 16)
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack {
                Text(pending ? tr("部分热量待填写", "Some calories missing")
                     : known ? tr("已完成目标的 \(percent)%", "\(percent)% of goal")
                     : tr("还没有填写热量", "No calories logged"))
                    .tasteFont(13, .medium)
                Spacer(minLength: 4)
                Button { flow.push(.goal) } label: {
                    Text(tr("调整目标  ›", "Edit goal  ›")).tasteFont(14, .medium).foregroundStyle(Palette.green)
                        .frame(minWidth: AppLanguage.current == .english ? 88 : 112, minHeight: 44).contentShape(Rectangle())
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
                    Text(info.foods.isEmpty ? tr("查看分析", "View analysis") : info.names())
                        .tasteFont(12).foregroundStyle(Palette.muted).lineLimit(2)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(info.hasValue ? "\(info.kcal) kcal" : tr("待核对", "Review"))
                    .tasteFont(14, .bold).foregroundStyle(Palette.green)
                    .lineLimit(1).minimumScaleFactor(0.68).frame(minWidth: 78)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 76)
                .card(16, shadow: false)
        }
    }
}
