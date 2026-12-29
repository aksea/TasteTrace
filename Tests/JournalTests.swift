import Foundation
import Testing
@testable import TasteTrace

@MainActor
struct JournalTests {
    let temp = LocalJournal(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
    let day = Date(timeIntervalSince1970: 1797395640)
    var camera: DemoCamera { DemoCamera(sample: .closeRice, date: day) }
    func cleanup() { try? FileManager.default.removeItem(at: temp.folder) }

    @Test func samplesAreReadable() throws {
        for item in Sample.allCases {
            let photo = try item.photo(at: day)
            #expect(try FoodPhoto.decode(photo.jpeg).width > 500)
            #expect(FoodPhoto.photoDate(photo.jpeg) == nil)
            #expect(item.group == item.alternate.group)
            #expect(item != item.alternate)
        }
    }

    @Test func persistAndDelete() throws {
        defer { cleanup() }
        let model = JournalModel(store: temp, today: day)
        #expect(model.meals.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.folder.path).isEmpty)
        let first = try temp.save(Sample.rice.photo(at: day), origin: .imported)
        let second = try temp.save(Sample.greens.photo(at: day.addingTimeInterval(7200)), origin: .imported)
        let nextDay = day.addingTimeInterval(86400)
        let saved = try temp.save(Sample.soup.photo(at: nextDay), origin: .imported)
        let restarted = JournalModel(store: temp, today: nextDay)
        #expect(restarted.meals.on(day) == [first, second])
        #expect(restarted.meals.on(nextDay) == [saved])
        for meal in restarted.meals { restarted.delete(meal) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.folder.path).isEmpty)
        #expect(JournalModel(store: temp, today: day).meals.isEmpty)
    }

    @Test func calendarKeepsItsEntryPointAndOnlyDemoCanViewOldFutureSamples() throws {
        defer { cleanup() }
        let model = JournalModel(store: temp, today: day)
        let flow = JournalFlow()
        let yesterday = day.addingTimeInterval(-86400)
        flow.openFromHome(.calendar, model: model, now: day)
        flow.selectDay(yesterday, model: model)
        #expect(flow.path == [.journal] && model.day == yesterday)
        flow.push(.daily)
        flow.push(.calendar)
        flow.selectDay(day, model: model)
        #expect(flow.path == [.journal, .daily] && model.day == day)
        let later = day.addingTimeInterval(86400)
        model.added(try temp.save(Sample.soup.photo(at: later), origin: .captured))
        #expect(flow.lastDay(in: model, now: day) == day)
        #expect(JournalFlow(demoStore: temp.demo).lastDay(in: model, now: day) == later)
    }

    @Test func demoExamplesAreIsolatedEditableAndSeededOnce() throws {
        defer { cleanup() }
        let personal = JournalModel(store: temp, today: day)
        let flow = JournalFlow(demoStore: temp.demo)
        #expect(flow.path == [.journal])
        let demo = DemoJournal.load(from: temp, today: day)
        let examples = demo.meals.on(day)
        #expect(demo.problem == nil)
        #expect(examples.map { $0.date.clock } == ["12:16", "18:26"])
        let history = demo.history(ending: day, count: 7)
        #expect(history.recorded.count == 7)
        #expect(history.days.allSatisfy { $0.mealCount == 2 && !$0.pending })
        #expect(Set(history.days.map { $0.intake.kcal }).count > 3)
        let foods = demo.meals.flatMap { demo.intake($0).foods }
        #expect(Set(foods.map(\.id)).count == foods.count)
        #expect(foods.allSatisfy { ($0.grams ?? 0) > 0 && ($0.kcal ?? 0) > 0 })
        let first = try #require(examples.first)
        let last = try #require(examples.last)
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: day))
        let lunch = try #require(demo.meals.on(yesterday).first)
        for (meal, number, food) in [(first, 2759, "西兰花"), (last, 2822, "红烧牛肉"), (lunch, 2756, "洋葱炒肉")] {
            let photo = try FoodPhoto.sample(number, at: day)
            #expect(try FoodPhoto.decode(photo.jpeg).width >= 1080)
            #expect(try Data(contentsOf: meal.url) == photo.jpeg)
            #expect(demo.intake(meal).foods.contains { $0.name == food })
        }
        try demo.saveFoods([Food(name: "米饭", group: .carbs, kcal: 220)], for: first)
        demo.delete(last)
        let reloaded = DemoJournal.load(from: temp, today: day)
        #expect(reloaded.meals.on(day) == [first])
        #expect(reloaded.intake(first).kcal == 220)
        #expect(personal.history(ending: day, count: 7).sum == 0)
        #expect(try temp.load().isEmpty)
        for meal in reloaded.meals { reloaded.delete(meal) }
        #expect(DemoJournal.load(from: temp, today: day.addingTimeInterval(86400)).meals.isEmpty)
    }

    @Test func sampleWeekUpgradesExistingDemoWithoutReplacingMealsOrGoals() throws {
        defer { cleanup() }
        try temp.prepare()
        let personalMeal = try temp.save(Sample.tray.photo(at: day), origin: .imported)
        let old = JournalModel(store: temp.demo, today: day)
        try old.saveGoal(2100)
        let saved = try old.store.save(Sample.soup.photo(at: day), origin: .captured)
        let foods = [Food(name: "自定义", group: .protein, kcal: 90)]
        try old.saveFoods(foods, for: saved)
        let demo = DemoJournal.load(from: temp, today: day)
        #expect(demo.problem == nil)
        #expect(demo.meals.count == 15)
        #expect(demo.meals.contains(saved))
        #expect(demo.intake(saved).foods == foods)
        #expect(demo.goal == 2100)
        #expect(try Data(contentsOf: saved.url) == Sample.soup.photo(at: day).jpeg)
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: day))
        let again = DemoJournal.load(from: temp, today: tomorrow)
        #expect(Set(again.meals) == Set(demo.meals))
        #expect(try temp.load() == [personalMeal])
        #expect(try temp.readGoal() == nil)
    }

    @Test func demoCaptureAndRetryStayWithinDay() async throws {
        defer { cleanup() }
        let end = DemoClock.latest(on: day)
        #expect(Calendar.current.isDate(end, inSameDayAs: day))
        #expect(!Calendar.current.isDate(end.addingTimeInterval(1), inSameDayAs: day))
        #expect(DemoClock.nextMeal(after: end.addingTimeInterval(-300), today: day) == end)
        let camera = DemoCamera(sample: .rice, date: end)
        let retry = try await camera.capture(attempt: 2)
        #expect(retry.takenAt == end)
        #expect(try retry.jpeg == Sample.riceWide.photo(at: day).jpeg)
        let next = end.addingTimeInterval(3600)
        try temp.demo.prepare()
        let archived = try temp.demo.save(Sample.rice.photo(at: next), origin: .captured)
        let model = DemoJournal.load(from: temp, today: day)
        #expect(model.meals.contains(archived))
        #expect(model.day <= end)
        #expect(model.meals.filter { $0.date > end } == [archived])
    }

    @Test func demoCaptureStaysSeparateAfterRestart() async throws {
        defer { cleanup() }
        try temp.prepare()
        let original = try temp.save(Sample.rice.photo(at: day), origin: .imported)
        try temp.demo.prepare()
        let flow = JournalFlow(demoStore: temp.demo)
        #expect(JournalFlow().demoSession == nil)
        let session = try #require(flow.demoSession)
        let result = try await session.handle(.candidate, camera: camera,
            verifier: ScriptedVerifier(first: .clear, second: .clear), stillEating: { true })
        guard case .saved(let simulated, 1) = result else {
            Issue.record("Demo capture failed"); return
        }
        flow.push(.daily)
        flow.back()
        let reopened = try #require(flow.demoSession)
        let retry = try await reopened.handle(.candidate, camera: camera,
            verifier: ScriptedVerifier(first: .clear, second: .clear), stillEating: { true })
        #expect(retry == .duplicate)
        #expect(JournalModel(store: temp, today: day).meals == [original])
        #expect(JournalModel(store: temp.demo, today: day).meals == [simulated])
        #expect(throws: CocoaError.self) { try temp.demo.delete(original) }
        try temp.demo.delete(simulated)
        #expect(try temp.load() == [original])
    }

    @Test func duplicateAndNewMeal() async throws {
        defer { cleanup() }
        try temp.prepare()
        let flow = CaptureSession(journal: temp)
        let verifier = ScriptedVerifier(first: .clear, second: .clear)
        func event(_ event: MealEvent) async throws -> CaptureResult {
            try await flow.handle(event, camera: camera, verifier: verifier, stillEating: { true })
        }
        guard case .saved(let meal, 1) = try await event(.candidate) else {
            Issue.record("First capture failed"); return
        }
        #expect(meal.date == day)
        #expect(try await event(.candidate) == .duplicate)
        #expect(try temp.load() == [meal])
        #expect(try await event(.ended) == .ended)
        _ = try await event(.candidate)
        #expect(try temp.load().count == 2)
    }

    @Test func retryUsesNewFrameAndItsTime() async throws {
        defer { cleanup() }
        try temp.prepare()
        let result = try await CaptureSession(journal: temp).handle(.candidate, camera: camera,
            verifier: ScriptedVerifier(first: .unclear, second: .clear), stillEating: { true })
        guard case .saved(let meal, 2) = result else { Issue.record("Retry failed"); return }
        #expect(meal.date == day.addingTimeInterval(1))
        #expect(try Data(contentsOf: meal.url) == Sample.rice.photo(at: day).jpeg)
        #expect(try temp.load() == [meal])
    }

    @Test func noFoodAndUnclearLimits() async throws {
        defer { cleanup() }
        try temp.prepare()
        let flow = CaptureSession(journal: temp)
        func check(_ first: Verdict, _ second: Verdict, _ ongoing: Bool, _ expected: CaptureResult) async throws {
            let verifier = ScriptedVerifier(first: first, second: second)
            let result = try await flow.handle(.candidate, camera: camera, verifier: verifier, stillEating: { ongoing })
            #expect(result == expected)
            #expect(try await flow.handle(.candidate, camera: camera, verifier: verifier, stillEating: { true }) == .duplicate)
            flow.end()
        }
        try await check(.absent,.clear,true,.discarded(.absent, attempts: 1))
        try await check(.unclear,.clear,false,.discarded(.unclear, attempts: 1))
        try await check(.unclear,.unclear,true,.discarded(.unclear, attempts: 2))
        try await check(.unclear,.absent,true,.discarded(.absent, attempts: 2))
        #expect(try temp.load().isEmpty)
    }
}

@Test func manualPhotoImport() throws {
    let sample = try Sample.greens.photo(at: .now)
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    try sample.jpeg.write(to: url)
    let source = try FoodPhoto.readFile(url)
    let preview = try FoodPhoto.decode(source, limit: 600)
    let copy = try FoodPhoto.jpeg(preview)
    #expect(try FoodPhoto.decode(copy).width == 600)
    #expect(try Data(contentsOf: url) == sample.jpeg)
    #expect(throws: PhotoError.self) { try FoodPhoto.decode(Data([0,1])) }
}

@Test @MainActor func archivedMealsRemainUntouchedAndInvisible() throws {
    let store = LocalJournal(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.folder) }
    try store.prepare()
    let photo = try Sample.rice.photo(at: .now)
    let personal = try store.save(photo, origin: .imported)
    let legacy = ["demo", "example"].map { store.folder.appending(path: "1634567890000_\($0)_\(UUID().uuidString).jpg") }
    for url in legacy { try photo.jpeg.write(to: url) }
    let model = JournalModel(store: store)
    #expect(model.meals == [personal])
    #expect(model.history(ending: .now, count: 30).sum == 0)
    for url in legacy { #expect(try Data(contentsOf: url) == photo.jpeg) }
}

@Test @MainActor func realCaptureUsesDeviceOrigin() async throws {
    let store = LocalJournal(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.folder) }
    try store.prepare()
    let camera = DemoCamera(sample: .rice, date: .now)
    let result = try await CaptureSession(journal: store).handle(.candidate, camera: camera,
        verifier: ScriptedVerifier(first: .clear, second: .clear), stillEating: { true })
    guard case .saved(let meal, _) = result else { Issue.record("Missing meal"); return }
    #expect(meal.origin == .captured)
    #expect(JournalModel(store: store).meals == [meal])
}
