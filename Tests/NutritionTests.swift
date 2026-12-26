import Foundation
import Testing
@testable import TasteTrace

@MainActor
struct NutritionTests {
    let store = LocalJournal(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
    let day = Date(timeIntervalSince1970: 1797395640)
    func cleanup() { try? FileManager.default.removeItem(at: store.folder) }

    @Test func oldPhotosAreNotAssignedSampleCalories() throws {
        defer { cleanup() }
        try store.prepare { [] }
        let meal = try store.save(Sample.rice.photo(at: day), origin: .imported)
        let model = JournalModel(store: store, today: day)
        #expect(model.visibleMeals == [meal])
        let summary = model.history(ending: day, count: 7)
        #expect(summary.days.count == 7)
        #expect(summary.days.last?.mealCount == 1)
        #expect(summary.days.last?.pending == true)
        #expect(summary.mean == nil)
        #expect(!model.intake(meal).hasValue)
    }

    @Test func pairedPhotosAndItemsSurviveRestartAndDelete() throws {
        defer { cleanup() }
        let model = JournalModel(store: store, today: day)
        let jpeg = try Sample.soup.photo(at: day).jpeg
        let meal = try store.saveImport(Sample.rice.photo(at: day), after: jpeg)
        model.added(meal)
        let items = [Food(name: "米饭", group: .carbs, grams: 130, kcal: 174),
                     Food(name: "汤", group: .vegetables)]
        try model.saveFoods(items, for: meal)
        let restarted = JournalModel(store: store, today: day)
        #expect(restarted.visibleMeals == [meal])
        #expect(try Data(contentsOf: store.afterURL(meal)) == jpeg)
        #expect(restarted.intake(meal).foods == items)
        #expect(restarted.intake(meal).energy(.carbs) == 174)
        #expect(restarted.intake(meal).incomplete)
        restarted.delete(meal)
        for url in [meal.url, store.afterURL(meal), store.foodURL(meal)] {
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
        #expect(JournalModel(store: store).visibleMeals.isEmpty)
    }

    @Test func sumsGroupMealsByDayAndExcludeMissingValues() throws {
        defer { cleanup() }
        let model = JournalModel(store: store, today: day)
        for (offset, amount) in [(0, 300), (0, 180), (-1, 0), (-6, 990), (-7, 600), (-29, 1500), (-30, 300)] {
            let date = try #require(Calendar.current.date(byAdding: .day, value: offset, to: day))
            let meal = try store.save(Sample.greens.photo(at: date), origin: .imported)
            model.added(meal)
            try model.saveFoods([Food(name: "测试", group: .protein, kcal: amount)], for: meal)
        }
        let week = model.history(ending: day, count: 7)
        #expect(week.days.last?.intake.kcal == 480)
        #expect(week.days.last?.mealCount == 2)
        #expect(week.recorded.count == 3)
        #expect(week.sum == 1470)
        #expect(week.mean == 490)
        #expect(model.history(ending: day, count: 14).sum == 2070)
        #expect(model.history(ending: day, count: 30).sum == 3570)
    }

    @Test func differentGoalsAndFoodInDemo() throws {
        defer { cleanup() }
        let model = JournalModel(store: store, today: day)
        #expect(model.usesExampleGoal)
        #expect(throws: (any Error).self) { try model.saveGoal(0) }
        try model.saveGoal(2000)
        model.enterDemo()
        #expect(model.goal == 1800)
        #expect(model.history(ending: day, count: 7).sum == 910)
        try model.saveGoal(2200)
        let sample = try #require(model.visibleMeals.on(day).first)
        try model.saveFoods([], for: sample)
        model.exitDemo()
        #expect(model.goal == 2000)
        #expect(model.history(ending: day, count: 7).mean == nil)
        let again = JournalModel(store: store, today: day)
        #expect(again.goal == 2000)
        again.enterDemo()
        #expect(again.goal == 2200)
        #expect(again.intake(sample).foods.isEmpty)
    }

    @Test func malformedMetadataDoesNotHidePhoto() throws {
        defer { cleanup() }
        try store.prepare { [] }
        let meal = try store.save(Sample.rice.photo(at: day), origin: .imported)
        try Data("broken".utf8).write(to: store.foodURL(meal))
        let model = JournalModel(store: store, today: day)
        #expect(model.visibleMeals == [meal])
        #expect(model.problem != nil)
        #expect(model.intake(meal).foods.isEmpty)
    }

    @Test func switchingPagesRestoresJournalAndEndsDemo() throws {
        defer { cleanup() }
        let model = JournalModel(store: store, today: day)
        let flow = JournalFlow()
        flow.push(.calendar)
        flow.journal()
        #expect(flow.path == [.journal])
        model.enterDemo()
        let meal = try #require(model.visibleMeals.first)
        flow.push(.analysis(meal))
        flow.push(.edit(meal))
        flow.back()
        #expect(flow.path.last == .analysis(meal))
        flow.journal()
        flow.push(.daily)
        flow.push(.summary)
        flow.push(.goal)
        flow.back()
        #expect(flow.path == [.journal, .daily, .summary])
        flow.home(model)
        #expect(flow.path.isEmpty)
        #expect(!model.isDemo)
        #expect(model.day == day)
        #expect(model.visibleMeals.isEmpty)
    }

    @Test func homeAssetsIncluded() throws {
        for name in ["Tomato", "Egg", "Broccoli", "Corn", "Rice", "Greens"] {
            let url = try #require(Bundle.tasteResources.url(forResource: name, withExtension: "png"))
            #expect(try FoodPhoto.decode(Data(contentsOf: url)).width > 150)
        }
    }
}
