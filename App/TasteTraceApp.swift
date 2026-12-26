import SwiftUI

#if !PHONE_PREVIEW
@main
struct TasteTraceApp: App {
    var body: some Scene {
        #if os(macOS)
        Window("TasteTrace", id: "journal") {
            JournalScreen().preferredColorScheme(.light)
                .frame(minWidth: 320, maxWidth: 800, minHeight: 480)
        }
        .defaultSize(width: 410, height: 848)
        .windowResizability(.contentSize)
        #else
        WindowGroup { JournalScreen() }
        #endif
    }
}

#endif

@MainActor @Observable
final class JournalModel {
    var day: Date
    var meals: [Meal] = []
    var items: [UUID: [Food]] = [:]
    var dailyGoal: Int?
    var problem: String?
    let store: LocalJournal
    let analyzer: (any MealAnalyzing)?

    init(store: LocalJournal = .app, today: Date = .now, analyzer: (any MealAnalyzing)? = nil) {
        self.analyzer = analyzer
        self.day = today
        self.store = store
        do {
            try store.prepare()
            meals = try store.load()
            for meal in meals {
                do { items[meal.id] = try store.readFoods(for: meal) }
                catch { problem = "部分食物明细无法读取，原始照片仍可查看。" }
            }
            do { dailyGoal = try store.readGoal() }
            catch { problem = "无法读取每日目标，请重新设置。" }
        } catch { problem = error.localizedDescription }
    }

    func added(_ meal: Meal) {
        day = meal.date
        meals.append(meal)
    }

    func delete(_ meal: Meal) {
        do {
            try store.delete(meal)
            items.removeValue(forKey: meal.id)
            meals.removeAll { $0.id == meal.id }
        } catch { problem = error.localizedDescription }
    }
}
