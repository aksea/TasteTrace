import SwiftUI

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

@MainActor @Observable
final class JournalModel {
    var day: Date
    var meals: [Meal] = []
    var items: [UUID: [Food]] = [:]
    var goals: [Bool: Int] = [:]
    private var personalDay: Date?
    var isDemo: Bool { personalDay != nil }
    var visibleMeals: [Meal] {
        meals.filter { ($0.origin == .example || $0.origin == .demo) == isDemo }
    }

    func enterDemo() {
        guard !isDemo else { return }
        personalDay = day
        day = visibleMeals.filter { $0.origin == .example }.map(\.date).max()
            ?? visibleMeals.map(\.date).max() ?? .now
    }

    func exitDemo() {
        guard let previous = personalDay else { return }
        session.end()
        currentDemo = nil
        personalDay = nil
        day = previous
    }

    var problem: String?
    var currentDemo: DemoSetup?
    let store: LocalJournal
    let session: CaptureSession

    init(store: LocalJournal = .app, today: Date = .now) {
        self.day = today
        self.store = store
        self.session = CaptureSession(journal: store)
        do {
            try store.prepare {
                try Sample.examples(on: today)
            }
            meals = try store.load()
            for meal in meals {
                do { items[meal.id] = try store.readFoods(for: meal) }
                catch { problem = "部分食物明细无法读取，原始照片仍可查看。" }
            }
            for demo in [false, true] {
                do { goals[demo] = try store.readGoal(demo: demo) }
                catch { problem = "无法读取每日目标，请重新设置。" }
            }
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
