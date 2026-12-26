import SwiftUI

@MainActor @Observable
final class JournalFlow {
    enum Page: Hashable {
        case journal, calendar, add, daily, summary, goal, analysis(Meal), edit(Meal), breakdown(Meal?)
    }
    enum Sheet: Identifiable {
        case demo, photo(Meal)
        var id: String {
            switch self {
            case .demo: "demo"
            case .photo(let meal): meal.id.uuidString
            }
        }
    }
    var path: [Page] = []
    var sheet: Sheet?
    func push(_ page: Page) { path.append(page) }
    func back() { if !path.isEmpty { path.removeLast() } }
    func journal() { path = [.journal] }
    func home(_ model: JournalModel) {
        if model.isDemo { model.exitDemo() }
        path = []
    }
}

struct JournalScreen: View {
    @ViewState private var model: JournalModel
    @ViewState private var flow: JournalFlow
    @Environment(\.scenePhase) private var phase
    @ViewState private var lastDay = Date.now

    init(model: JournalModel = JournalModel(), flow: JournalFlow = JournalFlow()) {
        _flow = State(initialValue: flow)
        _model = State(initialValue: model)
    }

    var body: some View {
        @Bindable var route = flow
        Group {
            #if os(iOS)
            NavigationStack(path: $route.path) {
                Home()
                    .navigationDestination(for: JournalFlow.Page.self) { page in
                        screen(page).navigationBarBackButtonHidden().toolbar(.hidden, for: .navigationBar)
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
            #else
            if let page = flow.path.last {
                screen(page)
                    .background {
                        switch page {
                        case .add, .edit: EmptyView()
                        default:
                            Button("返回") {
                                if page == .journal { flow.home(model) } else { flow.back() }
                            }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
                        }
                    }
            } else {
                Home()
            }
            #endif
        }
        .sheet(item: $route.sheet) { item in
            Group {
                switch item {
                case .demo: DemoPanel(model: model)
                case .photo(let meal): DetailPanel(meal: meal, model: model)
                }
            }
            #if os(macOS)
            .frame(width: 380, height: 620)
            #endif
            .journalStyle()
        }
        .environment(model).environment(flow)
        .journalStyle()
        .alert("操作未完成", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("好") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .onChange(of: phase) { if phase == .active { refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
    }

    @ViewBuilder private func screen(_ page: JournalFlow.Page) -> some View {
        switch page {
        case .journal: JournalDay()
        case .calendar: CalendarPanel(day: model.day)
        case .add: ImportPanel(model: model)
        case .daily: DailyEnergy()
        case .summary: GoalSummary()
        case .goal: GoalEditor(value: model.goal)
        case .analysis(let meal): AnalysisPanel(meal: meal)
        case .edit(let meal): FoodEditor(meal: meal, foods: model.intake(meal).foods)
        case .breakdown(let meal): Breakdown(meal: meal)
        }
    }

    private func refreshDay() {
        if Calendar.current.isDate(model.day, inSameDayAs: lastDay) { model.day = .now }
        lastDay = .now
    }
}

struct JournalDay: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var today: Bool { Calendar.current.isDateInToday(model.day) }

    var body: some View {
        let entries = model.visibleMeals.on(model.day)
        VStack(spacing: 0) {
            header
            dateBar.padding(.top, 16).padding(.bottom, 24)
            if entries.isEmpty {
                emptyDay
            } else {
                ScrollView {
                    LazyVStack(spacing: 26) {
                        ForEach(entries) { meal in MealTile(meal: meal) }
                        VStack(spacing: 16) {
                            addButton
                            shortcuts
                        }
                    }.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 16)
                }
                .padding(.horizontal, -14)
                .id(Calendar.current.startOfDay(for: model.day))
                .scrollIndicators(.hidden)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { gesture in
            let delta = gesture.translation
            guard abs(delta.width) > 65, abs(delta.width) > 2 * abs(delta.height) else { return }
            step(delta.width < 0 ? 1 : -1)
        })
        .pageLayout()
    }

    private var header: some View {
        HStack(spacing: 12) {
            if model.isDemo {
                Button { model.exitDemo() } label: {
                    Label("退出演示", systemImage: "chevron.left").tasteFont(15, .medium)
                }
                Spacer()
                Button { flow.sheet = .demo } label: {
                    Label("模拟拍摄", systemImage: "play.fill").tasteFont(14, .semibold)
                        .padding(.horizontal, 14).frame(minHeight: 34).background(Palette.light, in: Capsule())
                }
            } else {
                Text("TasteTrace").tasteFont(22, .heavy)
                Spacer(minLength: 4)
                Button { flow.home(model) } label: { Label("主页", systemImage: "chevron.left").tasteFont(13, .medium) }
                Menu {
                    Button { flow.push(.add) } label: { Label("补记一餐", systemImage: "plus") }
                    Button { flow.push(.daily) } label: { Label(today ? "今日热量" : "当日热量", systemImage: "chart.pie") }
                    Button { flow.push(.summary) } label: { Label("目标汇总", systemImage: "chart.bar") }
                    Divider()
                    Button { model.enterDemo() } label: { Label("进入演示日志", systemImage: "play.circle") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .fixedSize().accessibilityLabel("更多操作")
            }
        }.lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 44).foregroundStyle(Palette.green)
    }

    private var dateBar: some View {
        HStack(spacing: 0) {
            Button { flow.push(.calendar) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(today ? "Today" : "这一天").tasteFont(today ? 33 : 30, .bold)
                    Text(today ? model.day.shortDate : model.day.dayLabel).tasteFont(15).foregroundStyle(Palette.muted)
                }.lineLimit(1).minimumScaleFactor(0.64).frame(minHeight: 48).contentShape(Rectangle())
            }.accessibilityLabel("选择日期，" + model.day.dayLabel)
            Spacer(minLength: 2)
            dayButton(-1)
            dayButton(1).disabled(today && !model.isDemo)
        }
    }

    private func dayButton(_ value: Int) -> some View {
        Button { step(value) } label: {
            Image(systemName: value == 1 ? "chevron.right" : "chevron.left")
                .font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(value == 1 ? "后一天" : "前一天")
            .keyboardShortcut(value == 1 ? .rightArrow : .leftArrow, modifiers: [])
    }

    private func step(_ count: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: count, to: model.day),
              model.isDemo || Calendar.current.startOfDay(for: date) <= Date.now else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { model.day = date }
    }

    private var addButton: some View {
        Button {
            if model.isDemo { flow.sheet = .demo } else { flow.push(.add) }
        } label: {
            Label(model.isDemo ? "模拟拍摄" : "补记一餐", systemImage: model.isDemo ? "play.fill" : "plus")
        }.buttonStyle(FilledAction())
    }

    private var shortcuts: some View {
        let empty = model.visibleMeals.on(model.day).isEmpty
        let layout = empty ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 16))
        return layout {
            Button { flow.push(.daily) } label: {
                let name = today ? "今日热量" : "当日热量"
                Text(empty ? name : "查看" + name + "  ›")
                    .frame(maxWidth: .infinity, minHeight: 46).card(empty ? 12 : 23, shadow: false)
            }
            Button { flow.push(.summary) } label: {
                Text("目标汇总").frame(maxWidth: .infinity, minHeight: 46).card(12, shadow: false)
            }
        }.tasteFont(14, .medium).foregroundStyle(Palette.green)
    }

    private var emptyDay: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    VStack(spacing: 16) {
                        Image(systemName: "fork.knife").font(.system(size: 22, weight: .regular))
                            .foregroundStyle(Palette.green).frame(width: 76, height: 76)
                            .background(Palette.light, in: Circle()).accessibilityHidden(true)
                        Text(today ? "今天还没有记录" : "这一天没有记录")
                            .tasteFont(20, .bold).padding(.top, 4)
                        Text(model.isDemo ? "点「模拟拍摄」体验自动记录。" :
                                (today ? "还不能用眼镜自动记录，可以先选一张照片。" : "可以补记一餐，或选择其他日期。"))
                            .tasteFont(14).foregroundStyle(Palette.muted)
                        addButton.frame(maxWidth: 148).padding(.top, 6)
                        if !today {
                            Button("回到今天") { model.day = .now }
                                .frame(minHeight: 44).tasteFont(14, .medium).foregroundStyle(Palette.green)
                        } else if let recent = model.visibleMeals.max(by: { $0.date < $1.date }) {
                            Button("最近记录 · " + recent.date.dayLabel) { model.day = recent.date }
                                .frame(minHeight: 44).tasteFont(14, .medium).foregroundStyle(Palette.green)
                        }
                    }.multilineTextAlignment(.center)
                    Spacer(minLength: 24)
                    if today { shortcuts.padding(.bottom, min(54, proxy.size.height * 0.08)) }
                }.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}
