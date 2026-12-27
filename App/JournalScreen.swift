import SwiftUI

@MainActor @Observable
final class JournalFlow {
    enum Page: Hashable {
        case journal, settings, calendar, add, daily, summary, goal, analysis(Meal), edit(Meal), breakdown(Meal?)
    }
    // Keep the BLE delegate alive for the stop acknowledgement after dismissing the panel.
    let ring = RingLink()
    let demoSession: CaptureSession?
    var isDemo: Bool { demoSession != nil }
    var path: [Page] = []
    var photo: Meal?
    var startEdge: Edge = .trailing

    init(demoStore: LocalJournal? = nil) {
        demoSession = demoStore.map { CaptureSession(journal: $0) }
        if isDemo { path = [.journal] }
    }

    func openFromHome(_ destination: HomeDestination, model: JournalModel, now: Date = .now) {
        guard path.isEmpty else { return }
        model.day = now
        startEdge = destination == .settings ? .leading : .trailing
        switch destination {
        case .today: journal()
        case .calendar: path = [.calendar]
        case .settings: path = [.settings]
        }
    }

    var choosingEnergyDate: Bool { path.suffix(2) == [.daily, .calendar] }

    func selectDay(_ date: Date, model: JournalModel) {
        model.day = date
        if choosingEnergyDate { back() } else { journal() }
    }

    // Allow access to older demo builds' future-dated captures, without permitting new ones.
    func lastDay(in model: JournalModel, now: Date = .now) -> Date {
        guard isDemo, let last = model.meals.map(\.date).max() else { return now }
        return max(now, last)
    }

    func push(_ page: Page) { path.append(page) }
    func back() { if !path.isEmpty { path.removeLast() } }
    func journal() { path = [.journal] }
    func home() { path = [] }
}

struct JournalScreen: View {
    @ViewState private var model: JournalModel
    @ViewState private var flow: JournalFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ViewState private var lastDay = Date.now
    @AppStorage(AppLanguage.key) private var language = AppLanguage.chinese

    init(model: JournalModel = JournalModel(), flow: JournalFlow = JournalFlow()) {
        _flow = State(initialValue: flow)
        _model = State(initialValue: model)
    }

    var body: some View {
        @Bindable var route = flow
        ZStack {
            if let first = flow.path.first {
                pages(first)
                    .transition(reduceMotion ? .opacity : .move(edge: flow.startEdge))
            } else {
                Home(today: lastDay)
                    .transition(reduceMotion ? .opacity : .move(edge: flow.startEdge == .leading ? .trailing : .leading))
            }
        }
        .id(language)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: flow.path.isEmpty)
        .sheet(item: $route.photo) { meal in
            DetailPanel(meal: meal, model: model)
                #if os(macOS)
                .frame(width: 380, height: 620)
                #endif
                .journalStyle()
        }
        .environment(model).environment(flow)
        .journalStyle()
        .alert(tr("操作未完成", "Action failed"), isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button(tr("好", "OK")) { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .onChange(of: phase) { if phase == .active { refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
    }

    // Swipe destinations are siblings of Home. Deeper iPhone screens use native pushes.
    @ViewBuilder private func pages(_ first: JournalFlow.Page) -> some View {
        #if os(iOS)
        let detailPath = Binding<[JournalFlow.Page]>(
            get: { Array(flow.path.dropFirst()) },
            set: { if flow.path.first == first { flow.path = [first] + $0 } }
        )
        NavigationStack(path: detailPath) {
            screen(first)
                .navigationDestination(for: JournalFlow.Page.self) { page in
                    screen(page).navigationBarBackButtonHidden().toolbar(.hidden, for: .navigationBar)
                }
                .toolbar(.hidden, for: .navigationBar)
        }.id(first)
        #else
        let page = flow.path.last ?? first
        screen(page).background {
            switch page {
            case .add, .edit, .analysis, .calendar, .journal: EmptyView()
            default:
                Button(tr("返回", "Back")) { flow.back() }
                    .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
        #endif
    }

    @ViewBuilder private func screen(_ page: JournalFlow.Page) -> some View {
        switch page {
        case .journal: JournalDay()
        case .settings: SettingsPage()
        case .calendar: CalendarPanel(day: model.day)
        case .add: ImportPanel(model: model)
        case .daily: DailyEnergy()
        case .summary: GoalSummary()
        case .goal: GoalEditor(value: model.goal)
        case .analysis(let meal): AnalysisPanel(meal: meal)
        case .edit(let meal):
            FoodEditor(foods: model.intake(meal).foods, cancel: flow.back) { foods in
                do {
                    try model.saveFoods(foods, for: meal)
                    flow.back()
                } catch { model.problem = tr("无法保存食物明细。", "Couldn’t save the food details.") }
            }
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
    @ViewState private var menuOpen = false
    @ViewState private var capture = false
    private var today: Bool { Calendar.current.isDateInToday(model.day) }

    var body: some View {
        let entries = model.meals.on(model.day)
        VStack(spacing: 0) {
            header
            dateBar.padding(.top, 18).padding(.bottom, 18)
            if entries.isEmpty {
                emptyDay
            } else {
                ScrollView {
                    LazyVStack(spacing: 26) {
                        ForEach(entries) { meal in MealTile(meal: meal) }
                        if !flow.isDemo {
                            VStack(spacing: 16) {
                                addButton
                                shortcuts
                            }
                        }
                    }.padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 16)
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
        .allowsHitTesting(!menuOpen)
        .accessibilityHidden(menuOpen || capture)
        .overlay {
            if menuOpen {
                Color.black.opacity(0.12).ignoresSafeArea()
                    .onTapGesture { menuOpen = false }
                    .accessibilityLabel(tr("关闭菜单", "Dismiss menu"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { menuOpen = false }
            }
        }
        .overlay(alignment: .topTrailing) {
            if menuOpen {
                VStack(alignment: .leading, spacing: 10) {
                    menuItem(JournalCopy.addMeal, .add)
                    menuItem(today ? tr("今日热量", "Today’s calories") : tr("当日热量", "Daily calories"), .daily)
                    menuItem(tr("目标汇总", "Summary"), .summary)
                }
                .padding(.horizontal, 12).padding(.vertical, 14).frame(maxWidth: 205).card(16, shadow: false)
                .padding(.top, 44).frame(maxWidth: .infinity, alignment: .trailing)
                .pageInsets()
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .topTrailing)))
            }
        }
        .background {
            Button(tr("返回", "Back")) {
                if menuOpen { menuOpen = false } else { flow.home() }
            }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: menuOpen)
        .sheet(isPresented: $capture) {
            if let demoSession = flow.demoSession {
                DemoPanel(model: model, session: demoSession)
                    #if os(macOS)
                    .frame(width: 380, height: 620)
                    #endif
                    .journalStyle()
            }
        }
    }

    private func menuItem(_ title: String, _ page: JournalFlow.Page) -> some View {
        Button {
            menuOpen = false
            flow.push(page)
        } label: {
            Text(title).tasteFont(14, .medium).foregroundStyle(Palette.green)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Palette.row, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder private var header: some View {
        if flow.isDemo {
            HStack {
                Button { flow.home() } label: {
                    Text(tr("‹ 退出演示", "‹ Exit demo")).tasteFont(15, .medium).frame(minHeight: 44).contentShape(Rectangle())
                }
                Spacer(minLength: 2)
                Button { flow.push(.daily) } label: {
                    Image(systemName: "chart.bar").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(tr("每日热量", "Daily calories"))
                Button { capture = true } label: {
                    Label(tr("模拟拍摄", "Simulate"), systemImage: "play.fill").tasteFont(14, .semibold)
                        .padding(.horizontal, 14).frame(minHeight: 34)
                        .background(Palette.light, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
            }.foregroundStyle(Palette.green)
        } else {
            journalHeader
        }
    }

    private var journalHeader: some View {
        HStack(spacing: 12) {
            Text("TasteTrace").tasteFont(22, .heavy)
            Spacer(minLength: 4)
            Button { flow.home() } label: {
                Text(tr("‹ 主页", "‹ Home")).tasteFont(13, .medium)
                    .frame(minWidth: 72, minHeight: 44).contentShape(Rectangle())
            }
            Button { menuOpen = true } label: {
                Image(systemName: "ellipsis").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel(tr("更多操作", "More options"))
        }.lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 44).foregroundStyle(Palette.green)
    }

    private var dateBar: some View {
        HStack(spacing: 0) {
            Button { flow.push(.calendar) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(today ? tr("今天", "Today") : tr("这一天", "Journal")).tasteFont(33, .bold)
                    Text(today && !flow.isDemo && AppLanguage.current == .chinese ? model.day.shortDate : model.day.dayLabel)
                        .tasteFont(15, .medium).foregroundStyle(Palette.muted)
                }.lineLimit(1).minimumScaleFactor(0.64).frame(minHeight: 48).contentShape(Rectangle())
            }.accessibilityLabel(tr("选择日期，", "Choose date, ") + model.day.dayLabel)
            Spacer(minLength: 2)
            dayButton(-1)
            let last = Calendar.current.isDate(model.day, inSameDayAs: flow.lastDay(in: model))
            dayButton(1).disabled(last).foregroundStyle(last ? Palette.light : Palette.ink)
        }
    }

    private func dayButton(_ value: Int) -> some View {
        Button { step(value) } label: {
            Image(systemName: value == 1 ? "chevron.right" : "chevron.left")
                .font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(value == 1 ? tr("后一天", "Next day") : tr("前一天", "Previous day"))
            .keyboardShortcut(value == 1 ? .rightArrow : .leftArrow, modifiers: [])
    }

    private func step(_ count: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: count, to: model.day),
              Calendar.current.startOfDay(for: date) <= flow.lastDay(in: model) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { model.day = date }
    }

    private var addButton: some View {
        Button {
            flow.push(.add)
        } label: {
            Label(JournalCopy.addMeal, systemImage: "plus")
        }.buttonStyle(FilledAction())
    }

    private var shortcuts: some View {
        let empty = model.meals.on(model.day).isEmpty
        let layout = empty ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 16))
        return layout {
            Button { flow.push(.daily) } label: {
                let name = today ? tr("今日热量", "Today’s calories") : tr("当日热量", "Daily calories")
                Text(empty ? name : tr("查看" + name, name) + "  ›")
                    .frame(maxWidth: .infinity, minHeight: 46).card(empty ? 12 : 23, shadow: false)
            }
            Button { flow.push(.summary) } label: {
                Text(tr("目标汇总", "Summary")).frame(maxWidth: .infinity, minHeight: 46).card(12, shadow: false)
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
                        Text(today ? tr("今天还没有记录", "No meals yet today") : tr("这一天没有记录", "No meals on this day"))
                            .tasteFont(20, .bold).padding(.top, 4)
                        if flow.isDemo {
                            Button(tr("模拟拍摄", "Simulate capture")) { capture = true }.buttonStyle(FilledAction(compact: true))
                        } else {
                            Text(today ? tr("选一张照片，记下今天吃了什么。", "Choose a photo to log a meal.") : tr("可以补记一餐，或选择其他日期。", "Log a meal or pick another date."))
                                .tasteFont(14).foregroundStyle(Palette.muted)
                            addButton.frame(maxWidth: 146).padding(.top, 6)
                        }
                        if !today {
                            Button(tr("回到今天", "Back to today")) { model.day = .now }
                                .frame(minHeight: 44).tasteFont(14, .medium).foregroundStyle(Palette.green)
                        }
                    }.multilineTextAlignment(.center)
                    .padding(.top, today ? 18 : 0)
                    Spacer(minLength: 24)
                    if today && !flow.isDemo { shortcuts.padding(.bottom, min(44, proxy.size.height * 0.07)) }
                }.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct SettingsPage: View {
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @AppStorage(AppLanguage.key) private var language = AppLanguage.chinese
    private enum Tool: Identifiable {
        case ring, demo, service
        var id: Self { self }
    }
    @ViewState private var tool: Tool?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { flow.home() } label: {
                Text(tr("‹ 主页", "‹ Home")).tasteFont(15, .medium).foregroundStyle(Palette.green)
                    .frame(minWidth: 64, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("设置", "Settings")).tasteFont(30, .bold).padding(.top, 28)
                    Text(tr("让 TasteTrace 更适合你", "Personalize TasteTrace")).tasteFont(14).foregroundStyle(Palette.muted)
                        .padding(.top, 10).padding(.bottom, 28)
                    HStack {
                        Label(tr("语言", "Language"), systemImage: "globe")
                            .tasteFont(16, .semibold)
                        Spacer(minLength: 8)
                        Picker(tr("语言", "Language"), selection: $language) {
                            Text(verbatim: "中文").tag(AppLanguage.chinese)
                            Text(verbatim: "English").tag(AppLanguage.english)
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 170)
                    }.padding(.horizontal, 18).frame(minHeight: 62)
                        .card(20, shadow: false).padding(.bottom, 14)
                    setting(tr("每日热量目标", "Daily calorie goal"), subtitle: tr("设置每天的摄入参考", "Set your daily target")) { flow.push(.goal) }
                        .card(20, shadow: false)
                    VStack(spacing: 0) {
                        setting(tr("热量识别", "Calorie analysis"),
                                subtitle: model.analyzer == nil
                                    ? tr("OpenPlate Inference · 未配置", "OpenPlate Inference · Not configured")
                                    : tr("OpenPlate Inference · 已配置", "OpenPlate Inference · Configured"),
                                symbol: "fork.knife") { tool = .service }
                        Divider().padding(.leading, 54)
                        setting(tr("智能戒指", "Smart ring"), symbol: "wave.3.right") { tool = .ring }
                        Divider().padding(.leading, 54)
                        setting(tr("演示日志", "Demo journal"), symbol: "play.circle") { tool = .demo }
                    }.card(20, shadow: false).padding(.top, 18)
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
        .pageLayout()
        .accessibilityHidden(tool != nil)
        .sheet(item: $tool) { selection in
            Group {
                switch selection {
                case .service: AnalysisServicePanel(model: model)
                case .ring: RingPanel(link: flow.ring)
                case .demo: DemoJournal(personal: model.store)
                }
            }
            #if os(macOS)
            .frame(width: 380, height: 620)
            #endif
            .journalStyle()
        }
    }

    private func setting(_ title: String, subtitle: String? = nil, symbol: String? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol).frame(width: 24).foregroundStyle(Palette.green)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).tasteFont(16, .semibold)
                    if let subtitle { Text(subtitle).tasteFont(12).foregroundStyle(Palette.muted) }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").tasteFont(12, .medium).foregroundStyle(Palette.muted)
            }.padding(.horizontal, 18).padding(.vertical, 12)
                .frame(minHeight: subtitle == nil ? 58 : 86).contentShape(Rectangle())
        }
    }
}
