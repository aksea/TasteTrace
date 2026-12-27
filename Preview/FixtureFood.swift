// Only the standalone preview links these meals. Each copy has its own food IDs.
extension Food {
    static var lunch: [Food] {
        [Food(name: "米饭", group: .carbs, grams: 150, kcal: 200),
         Food(name: "番茄炒蛋", group: .protein, grams: 150, kcal: 160),
         Food(name: "鸡肉", group: .protein, grams: 60, kcal: 80),
         Food(name: "青菜", group: .vegetables, grams: 100, kcal: 40)]
    }

    static var dinner: [Food] {
        [Food(name: "南瓜", group: .carbs, kcal: 90),
         Food(name: "鱼", group: .protein, kcal: 160),
         Food(name: "豆腐", group: .protein, kcal: 90),
         Food(name: "芹菜", group: .vegetables, kcal: 25),
         Food(name: "生菜", group: .vegetables, kcal: 15),
         Food(name: "卷心菜", group: .vegetables, kcal: 30),
         Food(name: "白萝卜", group: .vegetables, kcal: 20)]
    }
}
