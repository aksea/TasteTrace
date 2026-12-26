import Foundation

enum FoodGroup: String, Codable, CaseIterable, Identifiable {
    case carbs = "碳水", protein = "蛋白质", vegetables = "蔬菜"
    var id: Self { self }
}

struct Food: Identifiable, Equatable, Codable {
    var id = UUID()
    var name: String
    var group: FoodGroup
    var grams: Int?
    var kcal: Int?

    // Only the two bundled examples get sample values, never a personal photo.
    static func example(at date: Date) -> [Food] {
        if Calendar.current.component(.hour, from: date) < 15 {
            return [Food(name: "米饭", group: .carbs, grams: 150, kcal: 200),
                    Food(name: "番茄炒蛋", group: .protein, grams: 150, kcal: 160),
                    Food(name: "鸡肉", group: .protein, grams: 60, kcal: 80),
                    Food(name: "青菜", group: .vegetables, grams: 100, kcal: 40)]
        }
        return [Food(name: "米饭", group: .carbs, grams: 180, kcal: 240),
                Food(name: "鸡蛋", group: .protein, grams: 90, kcal: 130),
                Food(name: "时蔬", group: .vegetables, grams: 160, kcal: 60)]
    }
}

struct Intake {
    var foods: [Food]
    var kcal: Int { foods.compactMap(\.kcal).reduce(0, +) }
    var hasValue: Bool { foods.contains { $0.kcal != nil } }
    var incomplete: Bool { foods.isEmpty || foods.contains { $0.kcal == nil } }

    func energy(_ group: FoodGroup) -> Int {
        foods.filter { $0.group == group }.compactMap(\.kcal).reduce(0, +)
    }

    func names(in group: FoodGroup? = nil) -> String {
        foods.filter { group == nil || $0.group == group }.map(\.name).joined(separator: "、")
    }
}

struct DayTotal: Identifiable {
    let date: Date
    let intake: Intake
    let mealCount: Int
    let pending: Bool
    var id: Date { date }
}

struct History {
    let days: [DayTotal]
    var recorded: [DayTotal] { days.filter { $0.intake.hasValue } }
    var sum: Int { recorded.reduce(0) { $0 + $1.intake.kcal } }
    var mean: Int? {
        guard !recorded.isEmpty else { return nil }
        return Int((Double(sum) / Double(recorded.count)).rounded())
    }
}

extension LocalJournal {
    func afterURL(_ meal: Meal) -> URL { folder.appending(path: "\(meal.id).after.jpg") }
    func foodURL(_ meal: Meal) -> URL { folder.appending(path: "\(meal.id).foods.json") }

    func readFoods(for meal: Meal) throws -> [Food] {
        let url = foodURL(meal)
        if FileManager.default.fileExists(atPath: url.path) {
            return try JSONDecoder().decode([Food].self, from: Data(contentsOf: url))
        }
        return meal.origin == .example ? Food.example(at: meal.date) : []
    }

    func saveFoods(_ foods: [Food], for meal: Meal) throws {
        guard FileManager.default.fileExists(atPath: meal.url.path) else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(foods).write(to: foodURL(meal), options: .atomic)
    }

    func saveImport(_ photo: Photo, after: Data?) throws -> Meal {
        let meal = try save(photo, origin: .imported)
        do {
            try after?.write(to: afterURL(meal), options: .atomic)
            return meal
        } catch {
            try? delete(meal)
            throw error
        }
    }

    func goalURL(demo: Bool) -> URL {
        folder.appending(path: demo ? "demo-goal.json" : "goal.json")
    }

    func readGoal(demo: Bool) throws -> Int? {
        let url = goalURL(demo: demo)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let value = try JSONDecoder().decode(Int.self, from: Data(contentsOf: url))
        guard (1...99999).contains(value) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
}

extension JournalModel {
    var goal: Int { goals[isDemo] ?? 1800 }
    var usesExampleGoal: Bool { goals[isDemo] == nil }

    func saveGoal(_ value: Int) throws {
        guard (1...99999).contains(value) else { throw CocoaError(.validationNumberTooLarge) }
        try JSONEncoder().encode(value).write(to: store.goalURL(demo: isDemo), options: .atomic)
        goals[isDemo] = value
    }

    func saveFoods(_ foods: [Food], for meal: Meal) throws {
        try store.saveFoods(foods, for: meal)
        items[meal.id] = foods
    }

    func intake(_ meal: Meal) -> Intake { Intake(foods: items[meal.id] ?? []) }

    func history(ending end: Date, count: Int, calendar: Calendar = .current) -> History {
        let grouped = Dictionary(grouping: visibleMeals) { calendar.startOfDay(for: $0.date) }
        let days = (0..<count).reversed().compactMap { offset -> DayTotal? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: end)) else { return nil }
            let entries = grouped[day] ?? []
            let list = entries.map(intake)
            return DayTotal(date: day, intake: Intake(foods: list.flatMap(\.foods)),
                            mealCount: entries.count, pending: list.contains(where: \.incomplete))
        }
        return History(days: days)
    }
}
