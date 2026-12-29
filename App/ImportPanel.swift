import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ImportTime {
    enum Source { case suggested, exif, confirmed }

    private let day: Date
    private(set) var date: Date
    private(set) var source: Source = .suggested

    init(day: Date, now: Date = .now, calendar: Calendar = .current) {
        self.day = day
        date = Self.suggestion(on: day, now: now, calendar: calendar)
    }

    mutating func loadPhoto(captured: Date?, now: Date = .now, calendar: Calendar = .current) {
        guard source != .confirmed else { return }
        if let captured, captured <= now {
            date = captured
            source = .exif
        } else {
            date = Self.suggestion(on: day, now: now, calendar: calendar)
            source = .suggested
        }
    }

    mutating func confirm(_ date: Date, now: Date = .now) {
        self.date = min(date, now)
        source = .confirmed
    }

    private static func suggestion(on day: Date, now: Date, calendar: Calendar) -> Date {
        guard day < now, !calendar.isDate(day, inSameDayAs: now) else { return now }
        let time = calendar.dateComponents([.hour, .minute, .second], from: now)
        let proposed = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                                     second: time.second ?? 0, of: day,
                                     matchingPolicy: .nextTimePreservingSmallerComponents)
        guard let proposed, calendar.isDate(proposed, inSameDayAs: day) else { return day }
        return proposed
    }
}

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
    @ViewState private var time: ImportTime
    @ViewState private var before: Picture?
    @ViewState private var after: Picture?
    @ViewState private var loading = false
    @ViewState private var errorText: String?
    @ViewState private var editingTime = false
    @ViewState private var discard = false

    init(model: JournalModel) {
        self.model = model
        _time = State(initialValue: ImportTime(day: model.day))
    }

    var body: some View {
        VStack(spacing: 18) {
            let title = JournalCopy.addMeal
            PanelHeading(title: before != nil && after == nil ? title + tr(" · 已选照片", " · Photo selected") : title) {
                if before == nil { flow.back() } else { discard = true }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let before {
                        preview(before, isAfter: false)
                        Button { editingTime = true } label: {
                            ViewThatFits(in: .horizontal) {
                                HStack { timeLabel.fixedSize(); Spacer(minLength: 4); timeValue }
                                VStack(alignment: .leading) { timeLabel; timeValue }
                            }
                            .padding(.leading, 7).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .contentShape(Rectangle())
                        }.accessibilityHint(tr("修改拍摄日期和时间", "Change the date and time the photo was taken"))
                        if let after {
                            VStack(alignment: .leading, spacing: 10) {
                                preview(after, isAfter: true)
                                Text(tr("餐后照片已添加", "After-meal photo added")).tasteFont(12).foregroundStyle(Palette.muted)
                            }
                        } else {
                            VStack(spacing: 8) {
                                Text(tr("餐后", "After the meal")).tasteFont(23, .bold)
                                sourceMenu(isAfter: true) {
                                    Label(tr("点击添加", "Add photo"), systemImage: "photo").softAction().frame(width: 163)
                                }
                            }.frame(maxWidth: .infinity, minHeight: 190).card(16, shadow: false)
                        }
                    } else {
                        sourceMenu(isAfter: false) {
                            Text(tr("选择一张眼镜或手机拍摄的照片", "Choose a photo taken with your glasses or phone"))
                                .tasteFont(15).multilineTextAlignment(.center)
                                .padding(.horizontal, 14).padding(.top, 38)
                                .frame(maxWidth: .infinity, minHeight: 190)
                                .card().contentShape(Rectangle())
                        }
                        HStack(spacing: 10) {
                            Button { choose(after: false, album: true) } label: { Text(tr("从相册选择", "From Photos")).softAction() }
                            Button { choose(after: false, album: false) } label: { Text(tr("从文件选择", "From Files")).softAction() }
                        }
                    }
                }.padding(.horizontal, 14).padding(.top, before == nil ? 9 : 12).padding(.bottom, 20).disabled(loading)
            }.padding(.horizontal, -14)
            if loading { ProgressView(tr("正在读取照片…", "Loading photo…")).controlSize(.small) }
            if let errorText { Text(errorText).foregroundStyle(.red).tasteFont(14) }
            if let before {
                Button(tr("保存到日志", "Save to journal")) {
                    do {
                        let photo = Photo(jpeg: before.jpeg, takenAt: time.date)
                        let meal = try model.store.saveImport(photo, after: after?.jpeg)
                        model.added(meal)
                        flow.journal()
                    } catch {
                        errorText = tr("无法保存这餐，请重试。", "Couldn’t save this meal. Try again.")
                    }
                }.buttonStyle(FilledAction()).disabled(loading)
            }
        }
        .pageLayout()
        .alert(tr("放弃这次记录？", "Discard this entry?"), isPresented: $discard) {
            Button(tr("放弃", "Discard"), role: .destructive) { flow.back() }
            Button(tr("继续编辑", "Keep editing"), role: .cancel) {}
        }
        #if os(macOS)
        .sheet(isPresented: $editingTime) {
            CaptureTime(time: $time).frame(width: 380, height: 480)
        }
        #else
        .fullScreenCover(isPresented: $editingTime) { CaptureTime(time: $time) }
        #endif
        .photosPicker(isPresented: $photos, selection: $selection, matching: .images, preferredItemEncoding: .current)
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                Task { await load { try await Task.detached { try FoodPhoto.readFile(url) }.value } }
            case .failure: errorText = tr("无法打开文件，请重新选择。", "Couldn’t open the file. Choose another one.")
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
            Text(tr("拍摄时间", "Photo time")).tasteFont(14, .medium)
            let status = switch time.source {
            case .suggested: tr("请确认日期和时间。", "Check the date and time.")
            case .exif: tr("已读取照片时间", "From photo details")
            case .confirmed: tr("时间已确认", "Time confirmed")
            }
            Text(status).tasteFont(11).foregroundStyle(Palette.muted)
        }
    }

    private var timeValue: some View {
        HStack(spacing: 8) {
            Text(time.date.dayLabel)
            Spacer(minLength: 0)
            Text(time.date.clock).monospacedDigit()
        }
        .tasteFont(13, .medium).lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(minWidth: 158, maxWidth: AppLanguage.current == .english ? 218 : 188, minHeight: 36)
        .background(Color(rgb: 0xE9EDE6), in: Capsule())
    }

    private func preview(_ picture: Picture, isAfter: Bool) -> some View {
        Color.clear.aspectRatio(isAfter ? 1.95 : 1.5, contentMode: .fit)
            .overlay {
                Image(decorative: picture.image, scale: 1).resizable().scaledToFill()
            }.clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .topTrailing) {
                sourceMenu(isAfter: isAfter) {
                    Text(isAfter ? tr("餐后", "After") : tr("餐前", "Before")).tasteFont(16, .semibold)
                        .padding(.horizontal, 18).padding(.vertical, 5).frame(minHeight: 30)
                        .foregroundStyle(.white).background(.black.opacity(isAfter ? 0.73 : 1), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.fixedSize().padding(.trailing, 8).padding(.top, 3)
            }
    }

    private func sourceMenu<Content: View>(isAfter: Bool, @ViewBuilder label: () -> Content) -> some View {
        Menu {
            Button(tr("从相册选择", "From Photos")) { choose(after: isAfter, album: true) }
            Button(tr("从文件选择", "From Files")) { choose(after: isAfter, album: false) }
            if isAfter && after != nil {
                Button(tr("移除餐后照片", "Remove after-meal photo"), role: .destructive) { after = nil }
            }
        } label: { label() }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel(isAfter ? tr("选择餐后照片", "Choose an after-meal photo")
                : before == nil ? tr("选择餐前照片", "Choose a before-meal photo")
                : tr("替换餐前照片", "Replace the before-meal photo"))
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
                time.loadPhoto(captured: captured)
            }
        } catch {
            errorText = (error as? PhotoError ?? .unreadable).errorDescription
        }
    }
}

private struct CaptureTime: View {
    @Binding var time: ImportTime
    @ViewState private var draft: Date
    @ViewState private var expanded: DatePickerComponents?
    @Environment(\.dismiss) private var dismiss

    init(time: Binding<ImportTime>) {
        _time = time
        _draft = State(initialValue: time.wrappedValue.date)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("选择拍摄时间", "Set photo time")).tasteFont(24, .bold).minimumScaleFactor(0.8)
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }
                    .tasteFont(13, .medium).foregroundStyle(Palette.green)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(Palette.light, in: Capsule())
                    .frame(minHeight: 44).keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("拍摄日期与时间", "Date and time taken")).tasteFont(14).foregroundStyle(Palette.muted).padding(.bottom, 14)
                    pickerRow(.date, label: tr("日期", "Date"), value: draft.dayLabel)
                    pickerRow(.hourAndMinute, label: tr("时间", "Time"), value: draft.clock)
                }.padding(.top, 36).padding(.bottom, 18)
            }
            Button(tr("完成", "Done")) { time.confirm(draft); dismiss() }.buttonStyle(FilledAction())
        }.pageLayout()
    }

    private func pickerRow(_ components: DatePickerComponents, label: String, value: String) -> some View {
        let open = expanded == components
        return VStack(spacing: 0) {
            Button { expanded = open ? nil : components } label: {
                HStack {
                    Text(value).tasteFont(16, .medium).monospacedDigit()
                    Spacer()
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .tasteFont(12, .medium).foregroundStyle(Palette.green)
                }.padding(.horizontal, 18).frame(minHeight: 54).contentShape(Rectangle())
            }.accessibilityLabel(label).accessibilityValue(value)
            if open {
                DatePicker(label, selection: $draft, in: ...Date.now, displayedComponents: components)
                    #if os(iOS)
                    .datePickerStyle(.wheel)
                    #else
                    .datePickerStyle(.field)
                    #endif
                    .environment(\.locale, AppLanguage.current.locale)
                    .labelsHidden().frame(maxWidth: .infinity).padding(.bottom, 12)
            }
        }.card(16, shadow: false)
    }
}
