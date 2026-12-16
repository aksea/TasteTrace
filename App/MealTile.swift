import SwiftUI

struct MealTile: View {
    let meal: Meal
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(meal.date.clock).font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if meal.origin != .imported {
                        Text(meal.origin == .example ? "示例时间" : "模拟")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                    }
                }
                Color.clear.aspectRatio(1.55, contentMode: .fit)
                    .overlay { MealPhoto(meal: meal, fill: true) }
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            }.contentShape(Rectangle())
        }.accessibilityLabel("查看 \(meal.date.clock) 的照片")
    }
}

struct MealPhoto: View {
    let meal: Meal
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
        .task(id: meal.id) {
            let url = meal.url
            let size = fill ? 1000 : 2400
            do {
                let decoded = try await Task.detached(priority: .userInitiated) {
                    try FoodPhoto.decode(Data(contentsOf: url), limit: size)
                }.value
                if !Task.isCancelled { image = decoded }
            } catch { failed = true }
        }
    }
}

struct DetailPanel: View {
    let meal: Meal
    let model: JournalModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var deleting = false

    var body: some View {
        VStack {
            PanelHeading(title: meal.date.dayLabel + "  " + meal.date.clock)
            Spacer()
            MealPhoto(meal: meal).padding(.horizontal, 12)
            Spacer()
            Text(source).font(.system(size: 14)).foregroundStyle(Palette.muted)
            Button(role: .destructive) { deleting = true } label: {
                Label("删除记录", systemImage: "trash").foregroundStyle(.red).frame(height: 44)
            }.buttonStyle(.plain).padding(.bottom, 18)
        }
        .alert("删除这条餐食记录？", isPresented: $deleting) {
            Button("删除", role: .destructive) { dismiss(); model.delete(meal) }
            Button("取消", role: .cancel) {}
        } message: { Text("同时删除应用内的照片副本，原图会保留。") }
    }

    private var source: String {
        switch meal.origin {
        case .example: "眼镜实拍 · 时间为演示设定"
        case .demo: "模拟拍摄"
        case .imported: "本地导入"
        }
    }
}
