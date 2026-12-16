import SwiftUI
import UniformTypeIdentifiers

struct DemoSetup {
    let sample: Sample
    let date: Date
    let first: Verdict
    let second: Verdict
    let continuing: Bool
}

struct DemoPanel: View {
    let model: JournalModel
    @ViewState private var sample: Sample = .rice
    @ViewState private var date: Date
    @ViewState private var first: Verdict = .clear
    @ViewState private var second: Verdict = .clear
    @ViewState private var continuing = true
    @ViewState private var busy = false
    @ViewState private var active: Bool
    @ViewState private var message = ""
    @ViewState private var importing = false
    @ViewState private var recording: URL?
    @Environment(\.dismiss) private var dismiss

    init(model: JournalModel) {
        self.model = model
        let setup = model.currentDemo
        let defaultTime = Calendar.current.date(bySettingHour: 12, minute: 34, second: 0, of: model.day)
        _date = State(initialValue: setup?.date ?? defaultTime ?? model.day)
        _sample = State(initialValue: setup?.sample ?? .rice)
        _first = State(initialValue: setup?.first ?? .clear)
        _second = State(initialValue: setup?.second ?? .clear)
        _continuing = State(initialValue: setup?.continuing ?? true)
        _active = State(initialValue: model.session.active)
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeading(title: "模拟拍摄")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("连续 \(MealTrigger.consecutive) 次得分 ≥ \(MealTrigger.threshold, specifier: "%.2f") 时模拟拍摄。照片和判断结果由你指定，仅保存到演示日志。")
                        .font(.system(size: 14)).foregroundStyle(Palette.muted).lineSpacing(4)
                    if !CoreMLMotion.available {
                        Text("当前构建仅含示例分数，未打包戒指模型。")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(Sample.allCases) { item in
                                Button { sample = item } label: {
                                    thumbnail(item)
                                        .overlay {
                                            if item == sample {
                                                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.spice, lineWidth: 3)
                                            }
                                        }
                                        .overlay(alignment: .topTrailing) {
                                            if item == sample {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(.white, Palette.spice).padding(6)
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
                            HStack(spacing: 14) {
                                thumbnail(sample.alternate).accessibilityLabel("补拍照片")
                                Text("同一餐的另一帧，用于模拟唯一一次补拍。")
                                    .font(.system(size: 13)).foregroundStyle(Palette.muted)
                            }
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
                        .background(Palette.peach, in: RoundedRectangle(cornerRadius: 12))
                }
                if recording != nil {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("正在本机分析戒指数据…").font(.footnote)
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
                    }.buttonStyle(.plain).foregroundStyle(Palette.spice).disabled(busy)
                }
                if active {
                    HStack {
                        Button("结束本餐") {
                            model.session.end()
                            model.currentDemo = nil
                            active = false
                            message = "本餐已结束，可以模拟下一餐。"
                            date = date.addingTimeInterval(3 * 3600)
                        }.foregroundStyle(Palette.spice)
                        Spacer()
                        Button("查看日志") { dismiss() }
                    }.buttonStyle(.plain).font(.system(size: 15, weight: .medium)).frame(height: 36)
                }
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
        defer { busy = false; active = model.session.active }
        do {
            let result = try await model.session.handle(event, camera: DemoCamera(sample: sample, date: date),
                verifier: ScriptedVerifier(first: first, second: second), stillEating: { continuing })
            model.currentDemo = DemoSetup(sample: sample, date: date, first: first, second: second, continuing: continuing)
            switch result {
            case .saved(let meal, let count):
                model.added(meal)
                message = (count == 2 ? "补拍 1 次后" : "") + "已保存 1 张照片，时间为 " + meal.date.clock + "。"
            case .discarded(let verdict, let count):
                message = (count == 2 ? "已补拍 1 次，" : "") + verdict.rawValue + "，未保存照片。"
            case .duplicate: message = "同一餐已处理，本次未拍照，也未新增记录。"
            case .ended: message = "本餐已结束。"
            }
            message = summary + message
        } catch { message = error.localizedDescription }
    }
}
