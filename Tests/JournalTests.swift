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
        #expect(model.meals.count == 2)
        let nextDay = day.addingTimeInterval(86400)
        let saved = try temp.save(Sample.soup.photo(at: nextDay), origin: .imported)
        let restarted = JournalModel(store: temp, today: nextDay)
        #expect(restarted.meals.on(day).map(\.date) == restarted.meals.map(\.date).sorted().prefix(2).map { $0 })
        #expect(restarted.meals.on(nextDay) == [saved])
        for meal in restarted.meals { restarted.delete(meal) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.folder.path).isEmpty)
        #expect(JournalModel(store: temp, today: day).meals.isEmpty)
    }

    @Test func duplicateAndNewMeal() async throws {
        defer { cleanup() }
        try temp.prepare { [] }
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
        try temp.prepare { [] }
        let result = try await CaptureSession(journal: temp).handle(.candidate, camera: camera,
            verifier: ScriptedVerifier(first: .unclear, second: .clear), stillEating: { true })
        guard case .saved(let meal, 2) = result else { Issue.record("Retry failed"); return }
        #expect(meal.date == day.addingTimeInterval(1))
        #expect(try Data(contentsOf: meal.url) == Sample.rice.photo(at: day).jpeg)
        #expect(try temp.load() == [meal])
    }

    @Test func noFoodAndUnclearLimits() async throws {
        defer { cleanup() }
        try temp.prepare { [] }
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

@Test @MainActor func independentJournals() async throws {
    let store = LocalJournal(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: store.folder) }
    let today = Calendar.current.startOfDay(for: .now)
    let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: today))
    let model = JournalModel(store: store, today: today)
    #expect(model.visibleMeals.isEmpty)
    let personal = try store.save(Sample.rice.photo(at: yesterday), origin: .imported)
    model.added(personal)
    model.enterDemo()
    #expect(model.visibleMeals.count == 2)
    #expect(model.visibleMeals.allSatisfy { $0.origin == .example })
    let result = try await model.session.handle(.candidate, camera: DemoCamera(sample: .rice, date: yesterday),
        verifier: ScriptedVerifier(first: .clear, second: .clear), stillEating: { true })
    guard case .saved(let demo, _) = result else { Issue.record("Missing demo meal"); return }
    model.added(demo)
    #expect(model.visibleMeals.on(yesterday) == [demo])
    model.day = today
    model.exitDemo()
    #expect(model.day == yesterday)
    #expect(!model.session.active)
    #expect(model.visibleMeals == [personal])
    let restarted = JournalModel(store: store)
    #expect(restarted.visibleMeals == [personal])
    restarted.enterDemo()
    restarted.delete(demo)
    restarted.exitDemo()
    #expect(restarted.visibleMeals == [personal])
    #expect(FileManager.default.fileExists(atPath: personal.url.path))
}
