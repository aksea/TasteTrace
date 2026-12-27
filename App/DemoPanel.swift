import SwiftUI
import UniformTypeIdentifiers

enum DemoClock {
    // Allow a simulated dinner later today, but keep the saved millisecond timestamp before midnight.
    static func latest(on day: Date = .now) -> Date {
        Calendar.current.dateInterval(of: .day, for: day)?.end.addingTimeInterval(-1) ?? day
    }

    static func nextMeal(after date: Date, today: Date = .now) -> Date {
        min(date.addingTimeInterval(3 * 3600), latest(on: today))
    }
}

struct DemoCamera: MealCamera {
    let sample: Sample
    let date: Date
    func capture(attempt: Int) async throws -> Photo {
        let frame = attempt == 1 ? sample : sample.alternate
        let time = min(date.addingTimeInterval(TimeInterval(attempt - 1)), DemoClock.latest(on: date))
        return try frame.photo(at: time)
    }
}

struct ScriptedVerifier: FoodVerifier {
    let first: Verdict
    let second: Verdict
    func check(_ photo: Photo, attempt: Int) async throws -> Verdict {
        attempt == 1 ? first : second
    }
}

struct DemoJournal: View {
    let personal: LocalJournal
    @Environment(\.dismiss) private var dismiss
    @ViewState private var flow: JournalFlow
    @ViewState private var model: JournalModel?

    init(personal: LocalJournal) {
        self.personal = personal
        _flow = State(initialValue: JournalFlow(demoStore: personal.demo))
    }

    var body: some View {
        Group {
            if let model {
                JournalScreen(model: model, flow: flow)
            } else {
                ProgressView()
            }
        }
        .task { if model == nil { model = Self.load(from: personal) } }
        .onChange(of: flow.path.isEmpty) { if flow.path.isEmpty { dismiss() } }
    }

    static func load(from personal: LocalJournal, today: Date = .now) -> JournalModel {
        let demo = personal.demo
        let model = JournalModel(store: demo, today: today)
        do {
            try DemoMenu.install(in: model, today: today)
        } catch { model.problem = error.localizedDescription }
        let upper = DemoClock.latest(on: today)
        model.day = model.meals.map(\.date).filter { $0 <= upper }.max() ?? today
        return model
    }
}

/// The portions and calories are illustrative. Only the photos are real.
private struct DemoMenu {
    let frame: Int
    let portions: [(String, FoodGroup, Int, Int)]

    static let grains = Self(frame: 2759, portions: [
        ("杂粮饭", .carbs, 200, 248), ("梅菜扣肉", .protein, 100, 316),
        ("西兰花", .vegetables, 120, 68), ("番茄炒生菜", .vegetables, 150, 92)
    ])
    static let skillet = Self(frame: 2756, portions: [
        ("米饭", .carbs, 180, 210), ("土豆丝", .carbs, 100, 116),
        ("洋葱炒肉", .protein, 160, 325), ("芹菜", .vegetables, 60, 31), ("包菜", .vegetables, 90, 43)
    ])
    static let noodles = Self(frame: 2822, portions: [
        ("宽面", .carbs, 250, 308), ("红烧牛肉", .protein, 110, 263),
        ("炒豆芽", .vegetables, 105, 68), ("白菜", .vegetables, 80, 37)
    ])
    static let rice = Self(frame: Sample.rice.rawValue, portions: [
        ("米饭", .carbs, 200, 232), ("番茄炒蛋", .protein, 150, 178),
        ("红烧肉", .protein, 90, 286), ("豆芽", .vegetables, 80, 32)
    ])
    static let greens = Self(frame: Sample.greens.rawValue, portions: [
        ("紫薯", .carbs, 180, 165), ("青菜", .vegetables, 90, 48),
        ("花菜", .vegetables, 80, 46), ("蛋花汤", .protein, 180, 75)
    ])

    // A completion marker, independent of the remaining meals, also upgrades an existing demo once.
    @MainActor static func install(in model: JournalModel, today: Date) throws {
        let store = model.store
        let marker = store.folder.appending(path: "sample-week-v1")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        let menu: [(Int, Int, Int, Self)] = [
            (0, 12, 16, .grains),  (0, 18, 26, .noodles),
            (1, 11, 54, .skillet), (1, 18, 37, .rice),
            (2, 12, 28, .noodles), (2, 17, 55, .greens),
            (3, 12,  8, .rice),    (3, 18, 23, .grains),
            (4, 11, 58, .greens),  (4, 18,  9, .skillet),
            (5, 12, 31, .noodles), (5, 18, 52, .rice),
            (6, 12, 12, .skillet), (6, 18, 16, .grains)
        ]
        let calendar = Calendar.current
        var inserted: [Meal] = []
        do {
            for (daysAgo, hour, minute, plate) in menu {
                guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today),
                      let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                      !model.meals.contains(where: { $0.date == time }) else { continue }
                let meal = try store.save(FoodPhoto.sample(plate.frame, at: time), origin: .captured)
                inserted.append(meal)
                let foods = plate.portions.map { Food(name: $0.0, group: $0.1, grams: $0.2, kcal: $0.3) }
                try model.saveFoods(foods, for: meal)
                model.added(meal)
            }
            try Data().write(to: marker, options: .atomic)
        } catch {
            for meal in inserted { model.delete(meal) }
            throw error
        }
    }
}

struct DemoPanel: View {
    let model: JournalModel
    let session: CaptureSession
    @Environment(\.dismiss) private var dismiss
    @ViewState private var sample: Sample = .rice
    @ViewState private var date: Date
    @ViewState private var first: Verdict = .clear
    @ViewState private var second: Verdict = .clear
    @ViewState private var continuing = true
    @ViewState private var busy = false
    @ViewState private var active = false
    @ViewState private var message = ""
    @ViewState private var importing = false
    @ViewState private var recording: URL?

    init(model: JournalModel, session: CaptureSession) {
        self.model = model
        let day = model.day
        self.session = session
        _active = State(initialValue: session.active)
        let noon = Calendar.current.date(bySettingHour: 12, minute: 34, second: 0, of: day)
        _date = State(initialValue: min(noon ?? day, DemoClock.latest()))
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeading(title: "模拟拍摄").padding(.horizontal, 20).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(Sample.allCases) { item in
                                Button { sample = item } label: {
                                    thumbnail(item)
                                        .overlay {
                                            if item == sample {
                                                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.green, lineWidth: 3)
                                            }
                                        }
                                        .overlay(alignment: .topTrailing) {
                                            if item == sample {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(.white, Palette.green).padding(6)
                                            }
                                        }
                                }.buttonStyle(.plain).accessibilityLabel("眼镜照片 " + String(item.rawValue))
                            }
                        }
                    }.scrollIndicators(.hidden)
                    DatePicker("拍摄时间", selection: $date, in: ...DemoClock.latest()).tasteFont(15, .medium)
                        .padding(14).card(16, shadow: false)
                    options("首次判断", selection: $first)
                    if first == .unclear {
                        Toggle("仍在进食", isOn: $continuing).toggleStyle(.switch)
                        if continuing {
                            thumbnail(sample.alternate).accessibilityLabel("补拍照片")
                            options("补拍判断", selection: $second)
                        }
                    }
                }.disabled(busy || active).padding(20)
            }
            VStack(spacing: 10) {
                if !message.isEmpty || active {
                    Text(message.isEmpty ? "本餐已触发，请先结束本餐再模拟下一餐。" : message)
                        .font(.system(size: 14, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(Palette.light, in: RoundedRectangle(cornerRadius: 12))
                }
                if recording != nil {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("正在分析戒指数据…").font(.footnote)
                        Spacer()
                        Button("取消") { recording = nil; busy = false }
                    }
                } else {
                    if !active && CoreMLMotion.available {
                        Button { importing = true } label: {
                            Label("用戒指 CSV 识别", systemImage: "waveform")
                        }.buttonStyle(FilledAction()).disabled(busy)
                    }
                    Button {
                        var source = ReplaySource()
                        guard let event = source.nextEvent() else { return }
                        busy = true
                        Task { await capture(event) }
                    } label: {
                        Label(active ? "再次触发同一餐" : "回放示例分数", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }.buttonStyle(.plain).foregroundStyle(Palette.green).frame(maxWidth: .infinity, minHeight: 46)
                        .card(23, shadow: false).disabled(busy)
                }
                HStack {
                    if active {
                        Button("结束本餐") {
                            session.end()
                            active = false
                            message = "本餐已结束，可以模拟下一餐。"
                            date = DemoClock.nextMeal(after: date)
                        }.foregroundStyle(Palette.green)
                    }
                    Spacer()
                    Button("返回演示日志") { dismiss() }.disabled(busy)
                }.buttonStyle(.plain).tasteFont(15, .medium).frame(height: 44)
            }.padding(.horizontal, 20).padding(.bottom, 16)
        }
        .interactiveDismissDisabled(busy)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText]) { result in
            switch result {
            case .success(let url):
                busy = true
                message = ""
                recording = url
            case .failure(let error): message = error.localizedDescription
            }
        }
        .task(id: recording) {
            guard let recording else { return }
            await analyze(recording)
        }
    }

    private func thumbnail(_ item: Sample) -> some View {
        Color.clear.frame(width: 105, height: 82).overlay {
            if let image = item.thumbnail {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            }
        }.clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func options(_ title: String, selection: Binding<Verdict>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Picker(title, selection: selection) {
                ForEach(Verdict.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
            }.pickerStyle(.segmented).controlSize(.large).labelsHidden()
        }.padding(16).card(16, shadow: false)
    }

    private func analyze(_ url: URL) async {
        do {
            let report = try await RingRecording.analyze(url)
            try Task.checkCancellation()
            if let first = report.first, let event = first.event {
                let seconds = Double(first.milliseconds - report.start) / 1000
                let summary = String(format: "第 %.2f 秒触发，得分 %.3f。", seconds, first.score)
                await capture(event, summary: summary)
            } else {
                message = String(format: "共 %d 个窗口，最高分 %.3f，未触发拍摄。", report.count, report.peak)
            }
        } catch {
            guard !Task.isCancelled else { return }
            message = error.localizedDescription
        }
        recording = nil
        busy = false
    }

    private func capture(_ event: MealEvent, summary: String = "") async {
        defer { busy = false; active = session.active }
        do {
            let camera = DemoCamera(sample: sample, date: min(date, DemoClock.latest()))
            let result = try await session.handle(event, camera: camera,
                verifier: ScriptedVerifier(first: first, second: second), stillEating: { continuing })
            switch result {
            case .saved(let meal, let count):
                model.added(meal)
                message = (count == 2 ? "补拍 1 次后" : "") + "已保存 1 张照片，时间为 " + meal.date.clock + "。"
            case .discarded(let verdict, let count):
                message = (count == 2 ? "已补拍 1 次，" : "") + verdict.rawValue + "，未保存照片。"
            case .duplicate: message = "本餐已处理。"
            case .ended: message = "本餐已结束。"
            }
            message = summary + message
        } catch { message = error.localizedDescription }
    }
}
