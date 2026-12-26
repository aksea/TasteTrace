import SwiftUI
import AppKit

@MainActor
final class PreviewData {
    let model: JournalModel
    let flow = JournalFlow()
    let directory: URL

    init() {
        directory = FileManager.default.temporaryDirectory.appending(path: "TasteTrace-Preview-" + UUID().uuidString)
        let store = LocalJournal(folder: directory)
        let now = Date()
        let calendar = Calendar.current
        model = JournalModel(store: store, today: now)
        do {
            for i in 0..<30 {
                let day = calendar.date(byAdding: .day, value: -i, to: now)!
                let noon = calendar.date(bySettingHour: 12, minute: 34, second: 0, of: day)!
                let meal = try store.saveImport(Sample.rice.photo(at: noon), after: Sample.riceWide.photo(at: noon).jpeg)
                model.added(meal)
                try model.saveFoods(Food.lunch, for: meal)
                if i == 0 {
                    let evening = calendar.date(bySettingHour: 18, minute: 45, second: 0, of: day)!
                    let dinner = try store.saveImport(Sample.greens.photo(at: evening), after: nil)
                    model.added(dinner)
                    try model.saveFoods(Food.dinner, for: dinner)
                    continue
                }
                let morning = calendar.date(bySettingHour: 8, minute: 15, second: 0, of: day)!
                let breakfast = try store.saveImport(Sample.tray.photo(at: morning), after: nil)
                model.added(breakfast)
                try model.saveFoods([
                    Food(name: "燕麦", group: .carbs, grams: 60, kcal: 220 + i*13%64),
                    Food(name: "牛奶", group: .protein, grams: 250, kcal: 160),
                    Food(name: "番茄", group: .vegetables, grams: 120, kcal: 22)
                ], for: breakfast)
                let evening = calendar.date(bySettingHour: 18, minute: 45, second: 0, of: day)!
                let dinner = try store.saveImport(Sample.greens.photo(at: evening), after: nil)
                model.added(dinner)
                try model.saveFoods([
                    Food(name: "米饭", group: .carbs, kcal: 250 + i*53%150),
                    Food(name: "鸡肉", group: .protein, kcal: 240 + i*73%130),
                    Food(name: "蔬菜", group: .vegetables, kcal: 90 + i*17%88)
                ], for: dinner)
            }
        } catch { model.problem = error.localizedDescription }
        model.day = now
    }
}

struct PreviewScreen: View {
    let data: PreviewData
    var status: some View {
        HStack {
            Text("9:41").font(.system(size: 15,weight: .semibold)).frame(width: 62)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent").font(.system(size: 17))
            }.font(.system(size: 13,weight: .semibold))
        }.padding(.horizontal,30).frame(height: 43)
        .overlay { Capsule().fill(.black).frame(width: 110,height: 28) }
        .foregroundStyle(.black).allowsHitTesting(false).accessibilityHidden(true)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = min((geometry.size.width-24)/428,(geometry.size.height-24)/866)
            ZStack {
                let background = data.flow.path.isEmpty ? Home.paper : Palette.paper
                JournalScreen(model: data.model, flow: data.flow)
                    .padding(.top, data.flow.path.isEmpty ? 43 : 18).padding(.bottom, data.flow.path.isEmpty ? 18 : 8)
                    .background(background)
                    .overlay(alignment:.top) { status }
                    .overlay(alignment:.bottom) {
                        Capsule().fill(.black).frame(width:130,height:5).padding(.bottom,9)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .frame(width:410,height:848)
                    .clipShape(RoundedRectangle(cornerRadius:46,style:.continuous))
                    .padding(8)
                    .background(.black, in: RoundedRectangle(cornerRadius:54,style:.continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius:54,style:.continuous)
                            .stroke(Color(white:0.29),lineWidth:2).allowsHitTesting(false)
                    }
            }.frame(width:428,height:866)
                .scaleEffect(scale)
                .frame(width:428*scale,height:866*scale)
                .shadow(color:.black.opacity(0.16),radius:8,y:5)
                .frame(width:geometry.size.width,height:geometry.size.height)
        }.background(Color(rgb:0xE5EAE5))
        .environment(\.colorScheme,.light)
    }
}

@main
struct PhonePreview: App {
    let data = PreviewData()
    private var height: CGFloat { min(890,max(568,(NSScreen.main?.visibleFrame.height ?? 920)-57)) }
    private var width: CGFloat { max(352, (height-24)*428/866 + 24) }
    var body: some Scene {
        Window("TasteTrace · 手机预览（临时样例）",id:"phone") {
            PreviewScreen(data:data)
                .frame(minWidth:352,minHeight:548)
                .preferredColorScheme(.light)
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
                    try? FileManager.default.removeItem(at:data.directory)
                }
        }.defaultSize(width:width,height:height).windowResizability(.contentMinSize)
    }
}
