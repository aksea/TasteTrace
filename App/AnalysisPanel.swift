import SwiftUI

extension Food {
    var amountText: String {
        [grams.map { "\($0)g" }, kcal.map { "\($0) kcal" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The editor works on a copy. Only the analysis confirmation changes the journal.
struct MealReview {
    let meal: Meal
    var foods: [Food]

    @MainActor func confirm(in model: JournalModel, flow: JournalFlow) throws {
        try model.saveFoods(foods, for: meal)
        flow.push(.breakdown(meal))
    }
}

struct AnalysisPanel: View {
    let meal: Meal
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @ViewState private var draft: [Food]?
    @ViewState private var editing = false
    @ViewState private var discard = false
    @ViewState private var recognizing = false
    @ViewState private var attempted = false
    @ViewState private var recognitionNote: String?

    private var foods: [Food] { draft ?? model.intake(meal).foods }
    private var changed: Bool { foods != model.intake(meal).foods }

    var body: some View {
        if editing {
            FoodEditor(foods: foods, cancel: { editing = false }) { result in
                draft = result
                editing = false
            }
        } else {
            review
        }
    }

    private var review: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                Button(action: leave) {
                    Image(systemName: "chevron.left").tasteFont(15, .semibold)
                        .frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityLabel("返回").keyboardShortcut(.cancelAction)
                Text("餐食分析").tasteFont(23, .bold).foregroundStyle(Palette.ink)
                Spacer()
                Button("完成", action: leave)
                    .tasteFont(15, .semibold).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }.foregroundStyle(Palette.green)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button { flow.photo = meal } label: {
                        Color.clear.aspectRatio(1.56, contentMode: .fit)
                            .overlay { MealPhoto(url: meal.url, fill: true) }
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }.accessibilityLabel("查看完整照片")
                    Text(meal.date.dayLabel + "    ·  " + meal.date.clock)
                        .tasteFont(14, .medium).foregroundStyle(Palette.muted)
                        .padding(.top, 18).padding(.bottom, 10)
                    HStack {
                        Text(model.analyzer != nil && !foods.isEmpty ? "识别结果" : "食物明细")
                            .tasteFont(21, .bold)
                        Spacer()
                        if !foods.isEmpty {
                            Button { editing = true } label: {
                                Text("编辑").tasteFont(14, .semibold).foregroundStyle(Palette.green)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }.disabled(recognizing)
                        }
                    }.frame(minHeight: 44)
                    if recognizing {
                        ProgressView("正在识别食物…").frame(maxWidth: .infinity, minHeight: 90)
                    } else if foods.isEmpty {
                        if let recognitionNote {
                            Text(recognitionNote).tasteFont(14).foregroundStyle(Palette.muted)
                                .padding(.bottom, 12)
                        }
                        Button { editing = true } label: {
                            Label("添加食物", systemImage: "plus").tasteFont(16, .semibold)
                                .foregroundStyle(Palette.green)
                                .frame(maxWidth: .infinity, minHeight: 72).card()
                        }
                    } else {
                        Text("核对食物名称与分类").tasteFont(13).foregroundStyle(Palette.muted)
                            .padding(.bottom, 14)
                        VStack(spacing: 0) {
                            ForEach(foods) { item in
                                HStack(spacing: 12) {
                                    Text(item.name).tasteFont(16, .bold)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(item.group.rawValue).tasteFont(13).foregroundStyle(Palette.muted)
                                        .frame(minWidth: 110, alignment: .leading)
                                }.padding(.vertical, 6).frame(minHeight: 40)
                                    .accessibilityElement(children: .combine)
                                if item.id != foods.last?.id { Divider() }
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 14).card()
                    }
                }.padding(.horizontal, 16).padding(.bottom, 20)
            }.padding(.horizontal, -16)
            Button("保存分析") { save() }.buttonStyle(FilledAction()).disabled(foods.isEmpty || recognizing)
        }.pageLayout()
        .task { await recognizeIfNeeded() }
        .alert("保存对这餐的修改？", isPresented: $discard) {
            Button("保存分析") { save() }
            Button("放弃修改", role: .destructive) { flow.back() }
            Button("继续核对", role: .cancel) {}
        }
    }

    private func leave() {
        if changed { discard = true } else { flow.back() }
    }

    private func recognizeIfNeeded() async {
        guard !attempted, foods.isEmpty, let analyzer = model.analyzer else { return }
        attempted = true
        recognizing = true
        defer { recognizing = false }
        do {
            let result = try await analyzer.foods(for: meal)
            try Task.checkCancellation()
            if !result.isEmpty { draft = result }
        } catch is CancellationError {
            attempted = false
        } catch {
            recognitionNote = "暂时无法识别食物。"
        }
    }

    private func save() {
        do {
            try MealReview(meal: meal, foods: foods).confirm(in: model, flow: flow)
            draft = nil
        } catch { model.problem = error.localizedDescription }
    }
}

struct FoodEditor: View {
    private struct Draft: Identifiable {
        let id: UUID
        var name: String
        var group: FoodGroup
        var grams: String
        var kcal: String
        var expanded = false

        init(_ item: Food = Food(name: "", group: .carbs)) {
            id = item.id
            name = item.name
            group = item.group
            grams = item.grams.map(String.init) ?? ""
            kcal = item.kcal.map(String.init) ?? ""
        }

        var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
        var gramsText: String { grams.trimmingCharacters(in: .whitespacesAndNewlines) }
        var kcalText: String { kcal.trimmingCharacters(in: .whitespacesAndNewlines) }
        var error: String? {
            if !gramsText.isEmpty && !(1...99999).contains(Int(gramsText) ?? -1) { return "份量需为 1–99999 的整数" }
            if !kcalText.isEmpty && !(0...99999).contains(Int(kcalText) ?? -1) { return "热量需为 0–99999 的整数" }
            return nil
        }
        var food: Food? {
            guard !title.isEmpty, error == nil else { return nil }
            return Food(id: id, name: title, group: group, grams: Int(gramsText), kcal: Int(kcalText))
        }
        var disclosure: String {
            guard let text = food?.amountText, !text.isEmpty else { return "份量与热量" }
            return text
        }
    }

    let cancel: () -> Void
    let complete: ([Food]) -> Void
    @ViewState private var rows: [Draft]
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: UUID?
    private enum AmountField: Hashable {
        case grams(UUID), kcal(UUID)
    }
    @FocusState private var editingAmount: AmountField?

    init(foods: [Food], cancel: @escaping () -> Void, complete: @escaping ([Food]) -> Void) {
        self.cancel = cancel
        self.complete = complete
        _rows = State(initialValue: foods.isEmpty ? [Draft()] : foods.map(Draft.init))
    }

    var body: some View {
        let result = rows.compactMap(\.food)
        let valid = rows.allSatisfy { $0.title.isEmpty || $0.error == nil }
        VStack(spacing: 20) {
            HStack {
                Button("取消", action: cancel).keyboardShortcut(.cancelAction)
                    .tasteFont(15, .medium).foregroundStyle(Palette.green)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                Spacer()
                Text("编辑食物").tasteFont(22, .bold)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("核对食物名称与分类").tasteFont(14).foregroundStyle(Palette.muted)
                        VStack(spacing: 0) {
                            ForEach($rows) { $row in
                                editorRow($row)
                                if row.id != rows.last?.id { Divider() }
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 6).card(20, shadow: false)
                        Button { addFood() } label: {
                            Label("添加食物", systemImage: "plus")
                                .tasteFont(14, .semibold).foregroundStyle(Palette.green)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }.padding(.top, 6)
                }.scrollDismissesKeyboard(.interactively)
                .onChange(of: focus) {
                    if let focus { scroll.scrollTo(focus) }
                }
                .onChange(of: editingAmount) {
                    switch editingAmount {
                    case .grams(let id), .kcal(let id): scroll.scrollTo(id, anchor: .center)
                    case nil: break
                    }
                }
            }
            Button("完成编辑") { complete(result) }
                .buttonStyle(FilledAction()).disabled(!valid || result.isEmpty)
        }.pageLayout()
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if editingAmount != nil {
                    Spacer()
                    Button("完成") { editingAmount = nil }
                }
            }
        }
        #endif
    }

    private func editorRow(_ binding: Binding<Draft>) -> some View {
        let row = binding.wrappedValue
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 8) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    TextField("食物名称", text: binding.name, axis: .vertical)
                        .lineLimit(1...3).textFieldStyle(.plain).tasteFont(16, .semibold)
                        .focused($focus, equals: row.id).submitLabel(.next)
                        .onSubmit { next(after: row.id) }
                    Button { binding.wrappedValue.expanded.toggle() } label: {
                        HStack(spacing: 4) {
                            Text(row.disclosure).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.8)
                            Image(systemName: row.expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9))
                        }.tasteFont(12).foregroundStyle(Palette.muted).frame(minHeight: 32).contentShape(Rectangle())
                    }.accessibilityLabel("编辑 \(row.name) 的份量与热量")
                        .accessibilityValue(row.disclosure)
                }
                Menu {
                    Picker("食物类别", selection: binding.group) {
                        ForEach(FoodGroup.allCases) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                } label: {
                    Text(row.group == .protein ? "蛋白质类" : row.group.rawValue)
                        .tasteFont(13, .medium).padding(.horizontal, 12)
                        .frame(minWidth: 100, minHeight: 34)
                        .foregroundStyle(Palette.green).background(Palette.light, in: Capsule())
                        .frame(minHeight: 44)
                }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                    .accessibilityLabel("食物类别，" + row.group.rawValue)
            }
            if row.expanded {
                layout {
                    amount("份量", "g", binding.grams, .grams(row.id))
                    amount("热量", "kcal", binding.kcal, .kcal(row.id))
                }
            }
            if !row.title.isEmpty, let error = row.error {
                Text(error).tasteFont(12).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.vertical, 10).frame(minHeight: 76).id(row.id)
    }

    private func addFood() {
        if let last = rows.last, last.title.isEmpty {
            focus = last.id
            return
        }
        let row = Draft()
        rows.append(row)
        focus = row.id
    }

    private func next(after id: UUID) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        if i == rows.count - 1 { addFood() } else { focus = rows[i+1].id }
    }

    private func amount(_ title: String, _ unit: String, _ value: Binding<String>, _ field: AmountField) -> some View {
        HStack(spacing: 4) {
            TextField(title, text: value).textFieldStyle(.plain).focused($editingAmount, equals: field)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Text(unit).foregroundStyle(Palette.muted)
        }.tasteFont(14).padding(.horizontal, 10).frame(minHeight: 42)
            .background(Palette.row, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct Breakdown: View {
    let meal: Meal?
    @Environment(JournalModel.self) private var model
    @Environment(JournalFlow.self) private var flow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let day = meal == nil ? model.history(ending: model.day, count: 1).days.first : nil
        let info = meal.map { model.intake($0) } ?? day?.intake ?? Intake(foods: [])
        let pending = day?.pending ?? info.incomplete
        VStack(spacing: 12) {
            BackHeading(title: meal == nil ? "当日热量详情" : "热量分析", done: meal == nil ? nil : "完成") { flow.journal() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(meal.map { $0.date.dayLabel + "    ·  " + $0.date.mealName } ?? model.day.dayLabel)
                        .tasteFont(14, .medium).foregroundStyle(Palette.muted)
                        .padding(.bottom, 16)
                    energyCard(info)
                    HStack {
                        Text(meal == nil ? "食物类别明细" : "食物明细").tasteFont(20, .bold)
                        Spacer(minLength: 4)
                        if let meal {
                            Button { flow.push(.edit(meal)) } label: {
                                Text("调整食物").tasteFont(13, .semibold).foregroundStyle(Palette.green)
                                    .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                            }
                        }
                    }.frame(minHeight: 44).padding(.top, 18)
                    if meal == nil {
                        ForEach(FoodGroup.allCases) { group in
                            let name = group == .vegetables ? group.rawValue : group.rawValue + "类食物"
                            line(name, "估算热量", group, energy(group, in: info))
                        }
                    } else {
                        ForEach(info.foods) { item in
                            line(item.name, item.group.rawValue + (item.grams.map { "  ·  \($0) g" } ?? ""), item.group, item.kcal)
                        }
                    }
                    if pending {
                        Text(info.hasValue ? "部分热量待填写" : "热量待填写")
                            .tasteFont(13, .medium).foregroundStyle(Palette.muted).padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                            .padding(.top, 22)
                    }
                }.padding(.horizontal, 16).padding(.bottom, 12)
            }.padding(.horizontal, -16)
            Button(meal == nil ? "返回每日热量" : "返回日志") {
                if meal == nil { flow.back() } else { flow.journal() }
            }.buttonStyle(FilledAction())
        }.pageLayout()
    }

    private func energy(_ group: FoodGroup, in info: Intake) -> Int? {
        info.foods.contains { $0.group == group && $0.kcal != nil } ? info.energy(group) : nil
    }

    private func energyCard(_ info: Intake) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(meal == nil ? "当日估算热量" : "本餐估算热量")
                    .tasteFont(14, .medium).foregroundStyle(Palette.muted)
                Spacer()
                Text("按食物分类").tasteFont(12, .medium).foregroundStyle(Palette.green)
            }
            HStack(alignment: .lastTextBaseline, spacing: 24) {
                Text(info.hasValue ? info.kcal.formatted() : "—").tasteFont(42, .bold)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("kcal").tasteFont(14, .medium).foregroundStyle(Palette.muted)
            }.padding(.top, 6).padding(.bottom, 22).accessibilityElement(children: .combine)
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(FoodGroup.allCases) { group in
                        group.color.frame(width: proxy.size.width * CGFloat(info.energy(group)) / CGFloat(max(1, info.kcal)))
                    }
                }
            }.frame(height: 12).background(Palette.line).clipShape(Capsule()).accessibilityHidden(true)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                ForEach(FoodGroup.allCases) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Circle().fill(group.color).frame(width: 7, height: 7)
                            Text(group.rawValue).tasteFont(12, .medium)
                        }
                        Text(energy(group, in: info).map { "\($0) kcal" } ?? "—")
                            .tasteFont(12).foregroundStyle(Palette.muted).padding(.leading, 12)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                }
            }.padding(.top, 14)
        }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 24)
            .frame(minHeight: 201).card()
    }

    private func line(_ name: String, _ subtitle: String, _ group: FoodGroup, _ kcal: Int?) -> some View {
        HStack(spacing: 12) {
            Capsule().fill(group.color).frame(width: 6, height: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).tasteFont(16, .bold)
                Text(subtitle).tasteFont(12).foregroundStyle(Palette.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(kcal.map { "\($0) kcal" } ?? "—").tasteFont(15, .semibold)
                .frame(minWidth: meal == nil ? 98 : 88, alignment: .leading)
        }
        .padding(.vertical, 8).frame(minHeight: meal == nil ? 70 : 66)
        .overlay(alignment: .bottom) { Palette.line.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
