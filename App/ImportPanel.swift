import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ImportPanel: View {
    let model: JournalModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selection: PhotosPickerItem?
    @ViewState private var files = false
    @ViewState private var date: Date
    @ViewState private var image: CGImage?
    @ViewState private var jpeg: Data?
    @ViewState private var hasDate = false
    @ViewState private var loading = false
    @ViewState private var errorText: String?

    init(model: JournalModel) {
        self.model = model
        _date = State(initialValue: model.day)
    }

    var body: some View {
        VStack(spacing: 12) {
            PanelHeading(title: "补记一餐")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 285)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        VStack(spacing: 12) {
                            if loading {
                                ProgressView()
                            } else {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 38, weight: .light)).foregroundStyle(Palette.spice)
                                Text("选择一张眼镜或手机拍摄的照片").font(.system(size: 15))
                            }
                        }.frame(maxWidth: .infinity, minHeight: 190)
                            .background(Palette.peach, in: RoundedRectangle(cornerRadius: 18))
                    }
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                            sourceLabel("从相册选择", icon: "photo")
                        }
                        Button { files = true } label: { sourceLabel("从文件选择", icon: "folder") }
                    }.buttonStyle(.plain).disabled(loading)
                    if let errorText { Text(errorText).foregroundStyle(.red).font(.system(size: 14)) }
                    if image != nil {
                        DatePicker("拍摄时间", selection: $date, in: ...Date.now).font(.system(size: 14))
                        Text(hasDate ? "已读取拍摄时间，可手动调整。" : "未读取到拍摄时间，请确认日期和时间。")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Divider()
                    Label("仅在本机保存副本，原图保持不变。", systemImage: "lock")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                }.padding(.horizontal, 20)
            }
            if let jpeg {
                Button("保存到日志") {
                    do {
                        let meal = try model.store.save(Photo(jpeg: jpeg, takenAt: date), origin: .imported)
                        model.added(meal)
                        dismiss()
                    } catch { errorText = error.localizedDescription }
                }.buttonStyle(FilledAction()).disabled(loading).padding(20)
            }
        }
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

    nonisolated private func sourceLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.system(size: 14, weight: .medium))
            .foregroundStyle(Palette.spice).frame(maxWidth: .infinity, minHeight: 46)
            .background(Palette.peach, in: Capsule())
    }

    private func load(_ data: () async throws -> Data?) async {
        loading = true
        defer { loading = false }
        image = nil
        jpeg = nil
        errorText = nil
        do {
            guard let bytes = try await data() else { throw PhotoError.unreadable }
            let (preview, encoded, captured) = try await Task.detached(priority: .userInitiated) {
                let preview = try FoodPhoto.decode(bytes)
                return (preview, try FoodPhoto.jpeg(preview), FoodPhoto.photoDate(bytes))
            }.value
            image = preview
            jpeg = encoded
            hasDate = captured.map { $0 <= Date.now } ?? false
            date = min(captured ?? model.day, .now)
        } catch { errorText = error.localizedDescription }
    }
}
