import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ImportPanel: View {
    struct Picture {
        let image: CGImage
        let jpeg: Data
    }

    let model: JournalModel
    @Environment(JournalFlow.self) private var flow
    @ViewState private var selection: PhotosPickerItem?
    @ViewState private var files = false
    @ViewState private var photos = false
    @ViewState private var editingAfter = false
    @ViewState private var date: Date
    @ViewState private var before: Picture?
    @ViewState private var after: Picture?
    @ViewState private var hasDate = false
    @ViewState private var loading = false
    @ViewState private var errorText: String?
    @ViewState private var editingTime = false
    @ViewState private var discard = false

    init(model: JournalModel) {
        self.model = model
        _date = State(initialValue: min(model.day, .now))
    }

    var body: some View {
        VStack(spacing: 18) {
            let title = date.mealActionTitle
            PanelHeading(title: before != nil && after == nil ? title + " · 已选照片" : title) {
                if before == nil { flow.back() } else { discard = true }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let before {
                        preview(before, isAfter: false)
                        Button { editingTime = true } label: {
                            ViewThatFits(in: .horizontal) {
                                HStack { timeLabel; Spacer(); timeValue }
                                VStack(alignment: .leading) { timeLabel; timeValue }
                            }.contentShape(Rectangle())
                        }
                        if let after {
                            preview(after, isAfter: true)
                            Text("餐后照片已添加").tasteFont(13).foregroundStyle(Palette.muted)
                        } else {
                            VStack(spacing: 14) {
                                Text("餐后").tasteFont(23, .bold)
                                sourceMenu(isAfter: true) {
                                    Label("点击添加", systemImage: "photo").frame(width: 156).softAction()
                                }.fixedSize()
                            }.frame(maxWidth: .infinity, minHeight: 190).card(16, shadow: false)
                        }
                    } else {
                        VStack(spacing: 18) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .symbolRenderingMode(.hierarchical).foregroundStyle(Palette.green)
                                .font(.system(size: 30, weight: .regular))
                                .frame(width: 76, height: 76)
                                .background(Palette.light, in: Circle()).accessibilityHidden(true)
                            Text("选择一张眼镜或手机拍摄的照片").tasteFont(15, .medium)
                                .multilineTextAlignment(.center)
                        }.padding(16).frame(maxWidth: .infinity, minHeight: 190).card()
                        HStack(spacing: 10) {
                            Button { choose(after: false, album: true) } label: { Text("从相册选择").softAction() }
                            Button { choose(after: false, album: false) } label: { Text("从文件选择").softAction() }
                        }
                        Divider()
                        Label("仅在本机保存副本，原图保持不变。", systemImage: "lock")
                            .tasteFont(13).foregroundStyle(Palette.muted)
                    }
                }.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 20).disabled(loading)
            }.padding(.horizontal, -14)
            if loading { ProgressView("正在读取照片…").controlSize(.small) }
            if let errorText { Text(errorText).foregroundStyle(.red).tasteFont(14) }
            if let before {
                Button("保存到日志") {
                    do {
                        let photo = Photo(jpeg: before.jpeg, takenAt: date)
                        let meal = try model.store.saveImport(photo, after: after?.jpeg)
                        model.added(meal)
                        flow.journal()
                    } catch { errorText = error.localizedDescription }
                }.buttonStyle(FilledAction()).disabled(loading)
            }
        }
        .pageLayout()
        .alert("放弃这次记录？", isPresented: $discard) {
            Button("放弃", role: .destructive) { flow.back() }
            Button("继续编辑", role: .cancel) {}
        }
        .sheet(isPresented: $editingTime) {
            CaptureTime(date: $date)
                #if os(macOS)
                .frame(width: 350, height: 300)
                #else
                .presentationDetents([.medium, .large])
                #endif
                .journalStyle()
        }
        .photosPicker(isPresented: $photos, selection: $selection, matching: .images, preferredItemEncoding: .current)
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                Task { await load { try await Task.detached { try FoodPhoto.readFile(url) }.value } }
            case .failure(let error): errorText = error.localizedDescription
            }
        }
        .onChange(of: selection) {
            guard let item = selection else { return }
            Task {
                await load { try await item.loadTransferable(type: Data.self) }
                selection = nil
            }
        }
    }

    private var timeLabel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("拍摄时间").tasteFont(14, .medium)
            Text(hasDate ? "已读取拍摄时间，可手动调整。" : "请确认日期和时间。")
                .tasteFont(11).foregroundStyle(Palette.muted)
        }
    }

    private var timeValue: some View {
        Text(date.dayLabel + "     " + date.clock).monospacedDigit().tasteFont(14, .medium)
            .padding(.horizontal, 14).frame(minHeight: 42)
            .background(Palette.light, in: Capsule())
    }

    private func preview(_ picture: Picture, isAfter: Bool) -> some View {
        Color.clear.aspectRatio(isAfter ? 1.95 : 1.5, contentMode: .fit)
            .overlay {
                Image(decorative: picture.image, scale: 1).resizable().scaledToFill()
            }.clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .topTrailing) {
                sourceMenu(isAfter: isAfter) {
                    HStack(spacing: 5) {
                        Text(isAfter ? "餐后" : "餐前")
                        Image(systemName: "chevron.down").font(.caption2)
                    }.tasteFont(14, .semibold).padding(.horizontal, 14).frame(minHeight: 32)
                        .foregroundStyle(.white).background(.black.opacity(0.78), in: Capsule())
                        .frame(minHeight: 44)
                }.fixedSize().padding(.trailing, 8)
            }
    }

    private func sourceMenu<Content: View>(isAfter: Bool, @ViewBuilder label: () -> Content) -> some View {
        Menu {
            Button("从相册选择") { choose(after: isAfter, album: true) }
            Button("从文件选择") { choose(after: isAfter, album: false) }
            if isAfter && after != nil {
                Button("移除餐后照片", role: .destructive) { after = nil }
            }
        } label: { label() }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel(isAfter ? "选择餐后照片" : "替换餐前照片")
    }

    private func choose(after: Bool, album: Bool) {
        editingAfter = after
        if album { photos = true } else { files = true }
    }

    private func load(_ data: () async throws -> Data?) async {
        loading = true
        defer { loading = false }
        errorText = nil
        do {
            guard let bytes = try await data() else { throw PhotoError.unreadable }
            let (preview, encoded, captured) = try await Task.detached(priority: .userInitiated) {
                let preview = try FoodPhoto.decode(bytes)
                return (preview, try FoodPhoto.jpeg(preview), FoodPhoto.photoDate(bytes))
            }.value
            let picture = Picture(image: preview, jpeg: encoded)
            if editingAfter {
                after = picture
            } else {
                before = picture
                hasDate = captured.map { $0 <= Date.now } ?? false
                date = min(captured ?? model.day, .now)
            }
        } catch { errorText = error.localizedDescription }
    }
}

private struct CaptureTime: View {
    @Binding var date: Date
    @ViewState private var draft: Date
    @Environment(\.dismiss) private var dismiss

    init(date: Binding<Date>) {
        _date = date
        _draft = State(initialValue: date.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Text("选择拍摄时间").tasteFont(22, .bold)
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(.plain).foregroundStyle(Palette.green)
            }
            DatePicker("拍摄时间", selection: $draft, in: ...Date.now).labelsHidden()
                .datePickerStyle(.compact).frame(maxWidth: .infinity, minHeight: 68).card(16, shadow: false)
            Text("仅调整日志时间，不会修改原始照片。").tasteFont(13).foregroundStyle(Palette.muted)
            Spacer(minLength: 0)
            Button("完成") { date = draft; dismiss() }.buttonStyle(FilledAction())
        }.padding(22)
    }
}
