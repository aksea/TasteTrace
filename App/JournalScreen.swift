import SwiftUI

struct JournalScreen: View {
    enum Panel: Identifiable {
        case calendar, demo, add, ring, detail(Meal)
        var id: String {
            switch self {
            case .calendar: "calendar"
            case .demo: "demo"
            case .ring: "ring"
            case .add: "add"
            case .detail(let meal): meal.id.uuidString
            }
        }
    }

    @ViewState private var model: JournalModel
    @ViewState private var panel: Panel?
    @ViewState private var ring = RingLink()
    @Environment(\.scenePhase) private var phase
    @ViewState private var lastDay = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: JournalModel = JournalModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        let entries = model.visibleMeals.on(model.day)
        VStack(spacing: 0) {
            header.padding(.top, 8)
            dateBar.padding(.vertical, 10)
            if entries.isEmpty {
                emptyDay
            } else {
                ScrollView {
                    LazyVStack(spacing: 26) {
                        ForEach(entries) { meal in
                            MealTile(meal: meal) { panel = .detail(meal) }
                        }
                    }.padding(.top, 10).padding(.bottom, 30)
                }
                .id(Calendar.current.startOfDay(for: model.day))
                .scrollIndicators(.hidden)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { gesture in
            let delta = gesture.translation
            guard abs(delta.width) > 65, abs(delta.width) > 2 * abs(delta.height) else { return }
            step(delta.width < 0 ? 1 : -1)
        })
        .journalStyle()
        .sheet(item: $panel) { item in
            Group {
                switch item {
                case .calendar: CalendarPanel(model: model)
                case .demo: DemoPanel(model: model)
                case .ring: RingPanel(link: ring)
                case .add: ImportPanel(model: model)
                case .detail(let meal): DetailPanel(meal: meal, model: model)
                }
            }
            #if os(macOS)
            .frame(width: 380, height: item.id == "calendar" ? 410 : 690)
            #endif
            .journalStyle()
        }
        .alert("操作未完成", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("好") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .onChange(of: phase) {
            if phase == .active { refreshDay() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshDay() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if model.isDemo {
                Button { model.exitDemo() } label: {
                    Label("退出演示", systemImage: "chevron.left")
                        .font(.system(size: 15, weight: .medium)).frame(minHeight: 44)
                }
                Spacer()
                Button { panel = .demo } label: {
                    Label("模拟拍摄", systemImage: "play.fill")
                        .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14)
                        .frame(height: 34).background(Palette.peach, in: Capsule()).frame(height: 44)
                }
            } else {
                Text("TasteTrace").font(.system(size: 22, weight: .heavy, design: .rounded)).tracking(-0.7)
                Spacer()
                if !Calendar.current.isDateInToday(model.day) {
                    Button("回到今天") { model.day = .now }.font(.system(size: 14)).frame(height: 44)
                }
                Menu {
                    Button { panel = .add } label: { Label("补记一餐", systemImage: "photo.badge.plus") }
                    Button { panel = .ring } label: { Label("连接戒指", systemImage: "wave.3.right.circle") }
                    Divider()
                    Button { model.enterDemo() } label: { Label("进入演示日志", systemImage: "play.circle") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 23)).foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .fixedSize().padding(.trailing, -9).accessibilityLabel("更多操作")
            }
        }.foregroundStyle(Palette.spice)
    }

    private var dateBar: some View {
        let cal = Calendar.current
        let today = cal.isDateInToday(model.day)
        let weekday = ["周日","周一","周二","周三","周四","周五","周六"][cal.component(.weekday, from: model.day)-1]
        let title = today ? "今天" : cal.isDateInYesterday(model.day) ? "昨天" : weekday
        return HStack(spacing: 0) {
            Button { panel = .calendar } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 33, weight: .bold))
                    Text(model.day.dayLabel).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.muted)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.muted)
                }.lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 48)
            }.accessibilityLabel("选择日期，" + model.day.dayLabel)
            Spacer(minLength: 0)
            dayButton(-1)
            dayButton(1).disabled(today && !model.isDemo).opacity(today && !model.isDemo ? 0.22 : 1)
        }.padding(.trailing, -10)
    }

    private func dayButton(_ value: Int) -> some View {
        Button { step(value) } label: {
            Image(systemName: value == 1 ? "chevron.right" : "chevron.left")
                .font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel(value == 1 ? "后一天" : "前一天")
    }

    private func step(_ count: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: count, to: model.day),
              model.isDemo || Calendar.current.startOfDay(for: date) <= Date.now else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { model.day = date }
    }

    private var emptyDay: some View {
        let today = Calendar.current.isDateInToday(model.day)
        return VStack(spacing: 14) {
            Image(systemName: "fork.knife")
                .font(.system(size: 32, weight: .light)).foregroundStyle(Palette.spice)
                .frame(width: 76, height: 76).background(Palette.peach, in: Circle())
            Text(today ? "今天还没有记录" : "这一天没有记录")
                .font(.system(size: 20, weight: .semibold)).padding(.top, 5)
            if model.isDemo {
                Text("点右上角的「模拟拍摄」体验自动记录。")
                    .font(.system(size: 14)).foregroundStyle(Palette.muted)
            } else if today || model.visibleMeals.isEmpty {
                Text("还不能用眼镜自动记录，可以先选一张照片。")
                    .font(.system(size: 14)).foregroundStyle(Palette.muted)
                Button { panel = .add } label: {
                    Label("补记一餐", systemImage: "photo.badge.plus")
                        .font(.system(size: 16, weight: .semibold)).padding(.horizontal, 22)
                        .frame(height: 46).foregroundStyle(.white).background(Palette.spice, in: Capsule())
                }.padding(.top, 8)
            }
            if let recent = model.visibleMeals.max(by: { $0.date < $1.date }) {
                Button("最近记录 · " + recent.date.dayLabel) { model.day = recent.date }
                    .font(.system(size: 14)).foregroundStyle(Palette.spice).frame(height: 44)
            }
        }.multilineTextAlignment(.center).padding(.bottom, 54)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func refreshDay() {
        if Calendar.current.isDate(model.day, inSameDayAs: lastDay) { model.day = .now }
        lastDay = .now
    }
}

struct CalendarPanel: View {
    let model: JournalModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var date = Date.now
    var body: some View {
        VStack(spacing: 10) {
            PanelHeading(title: "选择日期")
            ScrollView {
                DatePicker("日期", selection: $date, in: ...(model.isDemo ? Date.distantFuture : Date.now), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().padding(.horizontal, 16)
            }
            HStack {
                Button("今天") { model.day = .now; dismiss() }.buttonStyle(.plain)
                    .foregroundStyle(Palette.spice).frame(width: 80, height: 44)
                Button("查看记录") { model.day = date; dismiss() }.buttonStyle(FilledAction())
            }.padding(.horizontal, 22).padding(.bottom, 16)
        }.onAppear { date = model.day }
        .presentationDetents([.height(530), .large])
    }
}
