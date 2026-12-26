import SwiftUI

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
            PanelHeading(title: "模拟拍摄").padding(.horizontal, 20).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("回放离线进食分数，连续 3 次达到 0.80 时触发。选一张眼镜实拍图，再指定模拟判断结果。")
                        .font(.system(size: 14)).foregroundStyle(Palette.muted).lineSpacing(4)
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
                        .background(Palette.light, in: RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    busy = true
                    Task { await trigger() }
                } label: {
                    Label(active ? "再次触发同一餐" : "模拟触发", systemImage: "play.fill")
                }.buttonStyle(FilledAction()).disabled(busy)
                if active {
                    HStack {
                        Button("结束本餐") {
                            model.session.end()
                            model.currentDemo = nil
                            active = false
                            message = "本餐已结束，可以模拟下一餐。"
                            date = date.addingTimeInterval(3 * 3600)
                        }.foregroundStyle(Palette.green)
                        Spacer()
                        Button("查看日志") { dismiss() }
                    }.buttonStyle(.plain).font(.system(size: 15, weight: .medium)).frame(height: 36)
                }
            }.padding(.horizontal, 20).padding(.bottom, 16)
        }.interactiveDismissDisabled(busy)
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

    private func trigger() async {
        defer { busy = false; active = model.session.active }
        var source = ReplaySource()
        guard let event = source.nextEvent() else { message = "分数未达到触发条件。"; return }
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
        } catch { message = error.localizedDescription }
    }
}
