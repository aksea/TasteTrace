import SwiftUI

struct AnalysisPanel: View {
    let meal: Meal
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow

    var body: some View {
        let info = model.intake(meal)
        VStack(spacing: 16) {
            BackHeading(title: "餐食分析", done: "完成") { flow.journal() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { flow.sheet = .photo(meal) } label: {
                        Color.clear.aspectRatio(1.65, contentMode: .fit)
                            .overlay { MealPhoto(url: meal.url, fill: true) }
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }.accessibilityLabel("查看完整照片")
                    Text(meal.date.dayLabel + "  ·  " + meal.date.clock)
                        .tasteFont(14).foregroundStyle(Palette.muted)
                    HStack {
                        Text(meal.origin == .example ? "示例食物" : "食物明细").tasteFont(20, .bold)
                        Spacer()
                        Button { flow.push(.edit(meal)) } label: {
                            Text("编辑").tasteFont(15, .medium).foregroundStyle(Palette.green)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    if info.foods.isEmpty {
                        Text("对照照片，手动填写食物名称、分类和热量。")
                            .tasteFont(14).foregroundStyle(Palette.muted)
                            .padding(20).frame(maxWidth: .infinity, alignment: .leading).card(16, shadow: false)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(info.foods) { item in
                                HStack {
                                    Text(item.name).tasteFont(16, .semibold)
                                    Spacer()
                                    Text(item.group.rawValue).tasteFont(13).foregroundStyle(Palette.muted)
                                }.frame(minHeight: 44)
                                if item.id != info.foods.last?.id { Divider() }
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 8).card(16, shadow: false)
                        Text(model.isDemo ? "演示数据仅用于展示，不代表照片中的实际食物与份量。" : "食物和热量由你填写，可随时编辑。")
                            .tasteFont(13).foregroundStyle(Palette.muted)
                    }
                }
            }
            Button(info.foods.isEmpty ? "添加食物" : "查看热量分析") {
                flow.push(info.foods.isEmpty ? .edit(meal) : .breakdown(meal))
            }.buttonStyle(FilledAction())
        }.pageLayout()
    }
}

struct FoodEditor: View {
    private struct Draft: Identifiable {
        let id: UUID
        var name: String
        var group: FoodGroup
        var grams: String
        var kcal: String

        init(_ item: Food = Food(name: "", group: .carbs)) {
            id = item.id
            name = item.name
            group = item.group
            grams = item.grams.map(String.init) ?? ""
            kcal = item.kcal.map(String.init) ?? ""
        }

        var food: Food? {
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty,
                  grams.isEmpty || (1...99999).contains(Int(grams) ?? -1),
                  kcal.isEmpty || (0...99999).contains(Int(kcal) ?? -1) else { return nil }
            return Food(id: id, name: title, group: group, grams: Int(grams), kcal: Int(kcal))
        }
    }

    let meal: Meal
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var rows: [Draft]
    @ViewState private var confirmClear = false

    init(meal: Meal, foods: [Food]) {
        self.meal = meal
        _rows = State(initialValue: foods.isEmpty ? [Draft()] : foods.map(Draft.init))
    }

    var body: some View {
        let valid = rows.allSatisfy { $0.food != nil }
        VStack(spacing: 18) {
            HStack {
                Button("取消") { flow.back() }.keyboardShortcut(.cancelAction).frame(minWidth: 44, minHeight: 44).foregroundStyle(Palette.green)
                Spacer()
                Text("编辑食物").tasteFont(22, .bold)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("核对食物名称与分类").tasteFont(14).foregroundStyle(Palette.muted)
                        VStack(spacing: 0) {
                            ForEach($rows) { $row in
                                VStack(spacing: 6) {
                                    HStack(spacing: 6) {
                                        TextField("食物名称", text: $row.name).textFieldStyle(.plain)
                                            .tasteFont(16, .semibold).frame(minHeight: 44)
                                        Menu {
                                            Picker("食物类别", selection: $row.group) {
                                                ForEach(FoodGroup.allCases) { category in
                                                    Text(category.rawValue).tag(category)
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text(row.group.rawValue)
                                                Image(systemName: "chevron.down").font(.caption2)
                                            }.tasteFont(13, .medium)
                                                .frame(minWidth: 82, minHeight: 34)
                                                .foregroundStyle(Palette.green).background(Palette.light, in: Capsule())
                                        }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                                        Button {
                                            let id = row.id
                                            rows.removeAll { $0.id == id }
                                        } label: {
                                            Image(systemName: "minus.circle").foregroundStyle(Palette.muted)
                                                .frame(width: 40, height: 44).contentShape(Rectangle())
                                        }.accessibilityLabel("移除食物 " + row.name)
                                    }
                                    HStack {
                                        amount("份量", "g", $row.grams)
                                        amount("热量", "kcal", $row.kcal)
                                    }
                                }.padding(.vertical, 12).id(row.id)
                                if rows.last?.id != row.id { Divider() }
                            }
                            Button {
                                let item = Draft()
                                rows.append(item)
                                withAnimation { scroll.scrollTo("add", anchor: .bottom) }
                            } label: {
                                Label("添加食物", systemImage: "plus").tasteFont(15, .medium)
                                    .foregroundStyle(Palette.green).frame(maxWidth: .infinity, minHeight: 48)
                            }.id("add")
                        }.padding(.horizontal, 16).card(18, shadow: false)
                        Text("名称必填。份量和热量可留空，填写时请使用整数。热量为该份食物的总热量。")
                            .tasteFont(13).foregroundStyle(Palette.muted)
                        if rows.contains(where: { !$0.name.isEmpty && $0.food == nil }) {
                            Text("请检查名称、份量和热量。份量应大于零，数值最多五位。").tasteFont(13).foregroundStyle(.red)
                        }
                    }
                }
            }
            Button("完成编辑") {
                if rows.isEmpty { confirmClear = true } else { save() }
            }.buttonStyle(FilledAction()).disabled(!valid)
        }.pageLayout()
        .alert("清空这餐的食物明细？", isPresented: $confirmClear) {
            Button("清空", role: .destructive) { save() }
            Button("取消", role: .cancel) {}
        } message: { Text("照片和拍摄时间会保留。") }
    }

    private func amount(_ title: String, _ unit: String, _ value: Binding<String>) -> some View {
        HStack(spacing: 4) {
            TextField(title, text: value).textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Text(unit).foregroundStyle(Palette.muted)
        }.tasteFont(14).padding(.horizontal, 10).frame(minHeight: 42)
            .background(Palette.row, in: RoundedRectangle(cornerRadius: 10))
    }

    private func save() {
        let items = rows.compactMap(\.food)
        guard items.count == rows.count else { return }
        do {
            try model.saveFoods(items, for: meal)
            flow.back()
        } catch { model.problem = error.localizedDescription }
    }
}

struct Breakdown: View {
    let meal: Meal?
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow

    var body: some View {
        let day = model.history(ending: model.day, count: 1).days.first
        let info = meal.map { model.intake($0) } ?? day?.intake ?? Intake(foods: [])
        let pending = meal == nil ? day?.pending == true : info.incomplete
        VStack(spacing: 14) {
            BackHeading(title: meal == nil ? "当日热量详情" : "热量分析", done: meal == nil ? nil : "完成") { flow.journal() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(meal.map { $0.date.dayLabel + "  ·  " + $0.date.mealName } ?? model.day.dayLabel)
                        .tasteFont(14).foregroundStyle(Palette.muted)
                    energyCard(info)
                    HStack {
                        Text(meal == nil ? "食物类别明细" : "食物明细").tasteFont(19, .bold)
                        Spacer()
                        if let meal {
                            Button { flow.push(.edit(meal)) } label: {
                                Text("调整食物").tasteFont(14, .medium).foregroundStyle(Palette.green).frame(minHeight: 44)
                            }
                        }
                    }
                    VStack(spacing: 0) {
                        if meal == nil {
                            ForEach(FoodGroup.allCases) { group in
                                let total = info.foods.contains { $0.group == group && $0.kcal != nil } ? info.energy(group) : nil
                                line(group.rawValue, "估算热量", group, total)
                            }
                        } else {
                            ForEach(info.foods) { item in
                                line(item.name, item.group.rawValue + (item.grams.map { "  ·  \($0) g" } ?? ""), item.group, item.kcal)
                            }
                        }
                    }
                    Text(pending ? "部分食物或餐次还没有填写热量，合计仅包含已填写的数值。" :
                            "热量为估算值，实际会随份量和烹饪方式变化。")
                        .tasteFont(12).foregroundStyle(Palette.muted).padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                }.padding(.horizontal, 14)
            }.padding(.horizontal, -14)
            Button(meal == nil ? "返回每日热量" : "返回日志") {
                if meal == nil { flow.back() } else { flow.journal() }
            }.buttonStyle(FilledAction())
        }.pageLayout()
    }

    private func energyCard(_ info: Intake) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(meal == nil ? "当日估算热量" : "本餐估算热量")
                Spacer()
                Text(model.isDemo ? "示例数据" : "手动填写").foregroundStyle(Palette.green)
            }.tasteFont(13).foregroundStyle(Palette.muted)
            HStack(alignment: .lastTextBaseline) {
                Text(info.hasValue ? info.kcal.formatted() : "—").tasteFont(40, .bold)
                Text("kcal").tasteFont(15).foregroundStyle(Palette.muted)
            }
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(FoodGroup.allCases) { group in
                        group.color.frame(width: proxy.size.width * CGFloat(info.energy(group)) / CGFloat(max(1, info.kcal)))
                    }
                }
            }.frame(height: 12).background(Palette.line).clipShape(Capsule())
            HStack(alignment: .top, spacing: 4) {
                ForEach(FoodGroup.allCases) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Circle().fill(group.color).frame(width: 7, height: 7)
                            Text(group.rawValue).tasteFont(12, .medium)
                        }
                        Text(info.foods.contains { $0.group == group && $0.kcal != nil } ? "\(info.energy(group)) kcal" : "—")
                            .tasteFont(12).foregroundStyle(Palette.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(20).card()
    }

    private func line(_ name: String, _ subtitle: String, _ group: FoodGroup, _ kcal: Int?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Capsule().fill(group.color).frame(width: 6, height: 30)
                VStack(alignment: .leading, spacing: 5) {
                    Text(name).tasteFont(16, .bold)
                    Text(subtitle).tasteFont(12).foregroundStyle(Palette.muted)
                }
                Spacer()
                Text(kcal.map { "\($0) kcal" } ?? "—").tasteFont(15, .semibold)
            }.frame(minHeight: 68)
            Divider()
        }
    }
}
