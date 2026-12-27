import SwiftUI
import UniformTypeIdentifiers

struct DemoCamera: MealCamera {
    let sample: Sample
    let date: Date
    func capture(attempt: Int) async throws -> Photo {
        let frame = attempt == 1 ? sample : sample.alternate
        return try frame.photo(at: date.addingTimeInterval(TimeInterval(attempt - 1)))
    }
}

struct ScriptedVerifier: FoodVerifier {
    let first: Verdict
    let second: Verdict
    func check(_ photo: Photo, attempt: Int) async throws -> Verdict {
        attempt == 1 ? first : second
    }
}

struct DemoPanel: View {
    @ViewState private var model: JournalModel
    @ViewState private var session: CaptureSession
    @ViewState private var showLog = false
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

    init(store: LocalJournal, day: Date) {
        let demo = store.demo
        _model = State(initialValue: JournalModel(store: demo, today: day))
        _session = State(initialValue: CaptureSession(journal: demo))
        let noon = Calendar.current.date(bySettingHour: 12, minute: 34, second: 0, of: day)
        _date = State(initialValue: noon ?? day)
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
                    DatePicker("模拟拍摄时间", selection: $date).font(.system(size: 14))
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
                    }.buttonStyle(.plain).foregroundStyle(Palette.green).disabled(busy)
                }
                HStack {
                    if active {
                        Button("结束本餐") {
                            session.end()
                            active = false
                            message = "本餐已结束，可以模拟下一餐。"
                            date = date.addingTimeInterval(3 * 3600)
                        }.foregroundStyle(Palette.green)
                    }
                    Spacer()
                    Button("演示日志") { showLog = true }.disabled(busy)
                }.buttonStyle(.plain).tasteFont(15, .medium).frame(height: 44)
            }.padding(.horizontal, 20).padding(.bottom, 16)
        }
        .interactiveDismissDisabled(busy)
        .sheet(isPresented: $showLog) {
            VStack {
                PanelHeading(title: "演示日志")
                if let problem = model.problem {
                    Text(problem)
                } else if model.meals.isEmpty {
                    ContentUnavailableView("还没有模拟拍摄记录", systemImage: "photo")
                } else {
                    List {
                        ForEach(model.meals.sorted { $0.date > $1.date }) { meal in
                            VStack(alignment: .leading) {
                                Text(meal.date.dayLabel + "  " + meal.date.clock).tasteFont(16, .medium)
                                MealPhoto(url: meal.url).frame(maxHeight: 220)
                            }.swipeActions {
                                Button("删除", role: .destructive) { model.delete(meal) }
                            }
                        }
                    }.listStyle(.plain)
                }
            }.padding(18)
            #if os(macOS)
            .frame(width: 380, height: 580)
            #endif
            .journalStyle()
        }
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
        }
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
            let result = try await session.handle(event, camera: DemoCamera(sample: sample, date: date),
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
