import SwiftUI

struct MealTile: View {
    let meal: Meal
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow

    var body: some View {
        let info = model.intake(meal)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text(meal.date.clock).tasteFont(22, .bold).monospacedDigit()
                Text(meal.date.mealName + source).tasteFont(12).foregroundStyle(Palette.muted)
                Spacer()
                Button { flow.sheet = .photo(meal) } label: {
                    Image(systemName: "photo").tasteFont(16).foregroundStyle(Palette.green)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("查看 \(meal.date.clock) 的照片")
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("今天吃了什么").tasteFont(17, .bold)
                    Spacer()
                    Button { flow.push(.analysis(meal)) } label: {
                        Text("查看分析  ›").tasteFont(13, .medium).foregroundStyle(Palette.green)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                }.padding(.horizontal, 4)
                if info.foods.isEmpty {
                    Button { flow.sheet = .photo(meal) } label: {
                        Color.clear.aspectRatio(1.65, contentMode: .fit)
                            .overlay { MealPhoto(url: meal.url, fill: true) }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }.accessibilityLabel("查看完整照片")
                } else {
                    Button { flow.push(.analysis(meal)) } label: {
                        VStack(spacing: 8) {
                            ForEach([FoodGroup.vegetables, .carbs, .protein]) { group in
                                let names = info.names(in: group)
                                HStack(spacing: 12) {
                                    Capsule().fill(group.color).frame(width: 6, height: 22)
                                    Text(group.rawValue).frame(minWidth: 64, alignment: .leading)
                                    Text(names.isEmpty ? "—" : names).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .tasteFont(14, .medium).multilineTextAlignment(.leading)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .frame(minHeight: 44).background(Palette.row, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                Button {
                    flow.push(info.hasValue ? .breakdown(meal) : .edit(meal))
                } label: {
                    Text(info.hasValue ? (info.incomplete ? "已填写 " : "本餐估算 ") + "\(info.kcal) kcal" : "＋  补充食物与热量")
                        .tasteFont(13, .medium).foregroundStyle(Palette.green)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).contentShape(Rectangle())
                }.padding(.horizontal, 4)
            }.padding(.horizontal, 16).padding(.vertical, 6).card()
        }
    }

    private var source: String {
        switch meal.origin {
        case .imported: ""
        case .example: " · 示例"
        case .demo: " · 模拟"
        }
    }
}

struct MealPhoto: View {
    let url: URL
    var fill = false
    @ViewState private var image: CGImage?
    @ViewState private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if failed {
                Label("照片无法读取", systemImage: "photo").foregroundStyle(Palette.muted)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: url) {
            image = nil
            failed = false
            let size = fill ? 1000 : 2400
            do {
                let decoded = try await Task.detached(priority: .userInitiated) {
                    try FoodPhoto.decode(Data(contentsOf: url), limit: size)
                }.value
                if !Task.isCancelled { image = decoded }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct DetailPanel: View {
    let meal: Meal
    let model: JournalModel
    @Environment(JournalFlow.self) private var flow
    @Environment(\.dismiss) private var dismiss
    @ViewState private var deleting = false
    @ViewState private var after = false

    var body: some View {
        let second = model.store.afterURL(meal)
        VStack(spacing: 14) {
            PanelHeading(title: meal.date.dayLabel + "  " + meal.date.clock)
            if FileManager.default.fileExists(atPath: second.path) {
                Picker("餐前餐后", selection: $after) {
                    Text("餐前").tag(false)
                    Text("餐后").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            Spacer()
            MealPhoto(url: after ? second : meal.url)
            Spacer()
            Text(source).tasteFont(14).foregroundStyle(Palette.muted)
            Button(role: .destructive) { deleting = true } label: {
                Label("删除记录", systemImage: "trash").foregroundStyle(.red).frame(height: 44)
            }.buttonStyle(.plain)
        }.padding(18)
        .alert("删除这条餐食记录？", isPresented: $deleting) {
            Button("删除", role: .destructive) {
                dismiss()
                model.delete(meal)
                if !model.meals.contains(meal) { flow.journal() }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("餐前、餐后照片副本和食物明细将一起删除，原图会保留。") }
    }

    private var source: String {
        switch meal.origin {
        case .example: "眼镜实拍 · 时间为演示设定"
        case .demo: "模拟拍摄"
        case .imported: "本地导入"
        }
    }
}
