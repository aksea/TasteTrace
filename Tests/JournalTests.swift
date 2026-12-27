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

    @Test func demoCaptureStaysSeparateAfterRestart() async throws {
        defer { cleanup() }
        try temp.prepare()
        let original = try temp.save(Sample.rice.photo(at: day), origin: .imported)
        try temp.demo.prepare()
        let session = CaptureSession(journal: temp.demo)
        let result = try await session.handle(.candidate, camera: camera,
            verifier: ScriptedVerifier(first: .clear, second: .clear), stillEating: { true })
        guard case .saved(let simulated, 1) = result else {
            Issue.record("Demo capture failed"); return
        }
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
