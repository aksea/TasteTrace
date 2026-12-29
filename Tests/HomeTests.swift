import Foundation
import Testing
@testable import TasteTrace

@MainActor
struct HomeTests {
    @Test func horizontalSwipesAlwaysFollowTheVisibleCards() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Date(timeIntervalSince1970: 1234)
        let model = JournalModel(store: LocalJournal(folder: directory), today: old)
        let flow = JournalFlow()
        let now = Date.now
        let right = try #require(HomeDestination(swipe: CGSize(width: 84, height: -14)))
        let left = try #require(HomeDestination(swipe: CGSize(width: -86, height: 8)))
        flow.openFromHome(right, model: model, now: now)
        #expect(flow.path == [.settings])
        flow.push(.goal)
        flow.back()
        #expect(flow.path == [.settings])
        flow.home()
        flow.openFromHome(left, model: model, now: now)
        #expect(flow.path == [.calendar])
        // Ignore a second action from the same swipe while leaving home.
        flow.openFromHome(.today, model: model)
        #expect(flow.path == [.calendar])
        model.day = old
        flow.journal()
        flow.home()
        flow.openFromHome(.today, model: model, now: now)
        #expect(flow.path == [.journal])
        #expect(model.day == now)
        #expect(HomeDestination(swipe: CGSize(width: 50, height: 4)) == nil)
        #expect(HomeDestination(swipe: CGSize(width: 70, height: 115)) == nil)
    }

    @Test func stickersPushEachOtherAndDropAfterDragging() throws {
        let size = CGSize(width: 410, height: 855)
        var pile = StickerPile(stickers: [.tomato, .egg], size: size)
        pile.advance(by: 4)
        let picked = try #require(pile.bodies.firstIndex { $0.sticker == .tomato })
        let neighbor = try #require(pile.bodies.firstIndex { $0.sticker == .egg })
        // Leave room for the egg to move regardless of the random landing positions.
        pile.advance(by: 1, held: picked, target: CGPoint(x: 70, y: 192))
        pile.advance(by: 2, held: neighbor, target: CGPoint(x: 205, y: size.height))
        let egg = pile.bodies[neighbor]
        let tomato = pile.bodies[picked]
        #expect(pile.hit(CGPoint(x: tomato.x, y: tomato.y)) == picked)
        for i in 1...45 {
            let x = tomato.x + (egg.x - tomato.x) * CGFloat(i) / 45
            pile.advance(by: 1.0 / 60, held: picked, target: CGPoint(x: x, y: egg.y))
        }
        #expect(abs(egg.x - pile.bodies[neighbor].x) > 25 || abs(egg.y - pile.bodies[neighbor].y) > 25)
        pile.advance(by: 0.8, held: picked, target: CGPoint(x: -30, y: -50))
        #expect(pile.bodies[picked].y >= tomato.extent)
        #expect(pile.bodies[picked].x >= tomato.extent)
        pile.advance(by: 0.5, held: picked, target: CGPoint(x: 250, y: 192))
        #expect(abs(pile.bodies[picked].y - 192) < 1)
        pile.advance(by: 4)
        #expect(pile.bodies[picked].y > size.height / 2)
        for (i, a) in pile.bodies.enumerated() {
            for b in pile.bodies.dropFirst(i + 1) {
                #expect(hypot(a.x - b.x, a.y - b.y) >= a.radius + b.radius - 1)
            }
        }
    }

    @Test func manualTimeSurvivesPhotoReplacement() {
        let now = Date(timeIntervalSince1970: 1797395640)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let old = now.addingTimeInterval(-86400 * 3)
        var time = ImportTime(day: calendar.startOfDay(for: old), now: now, calendar: calendar)
        #expect(time.date == old)
        time.loadPhoto(captured: now.addingTimeInterval(1), now: now, calendar: calendar)
        #expect(time.date == old)
        time.loadPhoto(captured: now, now: now, calendar: calendar)
        #expect(time.date == now && time.source == .exif)
        time.confirm(old, now: now)
        time.loadPhoto(captured: nil, now: now, calendar: calendar)
        time.loadPhoto(captured: now, now: now, calendar: calendar)
        #expect(time.date == old && time.source == .confirmed)
    }

    @Test func dateAndRecordingLabels() throws {
        let now = Date.now
        #expect(JournalCopy.addMeal == "补记一餐")
        #expect(now.shortDate.count == 5)
        #expect(now.dayLabel.contains("月") && now.dayLabel.hasSuffix("日"))
    }

    @Test func matchingUsesNamesAndDeduplicatesIngredients() {
        let foods = [Food(name: "番茄炒蛋", group: .protein), Food(name: "西红柿", group: .vegetables),
                     Food(name: "米饭", group: .carbs), Food(name: "鸡蛋", group: .protein)]
        #expect(FoodSticker.matching(foods) == [.rice, .tomato, .egg])
        #expect(FoodSticker.matching([Food(name: "Scrambled eggs with rice", group: .protein)]) == [.rice, .egg])
        #expect(FoodSticker.matching([Food(name: "Eggplant", group: .vegetables)]) == [.eggplant])
        #expect(FoodSticker.matching([]).isEmpty)
        #expect(FoodSticker.matching([Food(name: "燕麦", group: .carbs)]).isEmpty)
        #expect(FoodSticker.matching([Food(name: "鱼香肉丝", group: .protein)]).isEmpty)
    }

    @Test func stickerNamesDistinguishSimilarIngredients() {
        func matches(_ name: String) -> Set<FoodSticker> {
            Set(FoodSticker.matching([Food(name: name, group: .vegetables)]))
        }
        #expect(matches("鱼香茄子和胡萝卜") == [.eggplant, .carrot])
        #expect(matches("胡萝卜、白萝卜和樱桃萝卜") == [.carrot, .radish])
        #expect(matches("蒜蓉西兰花、黄瓜、黄甜椒炒豌豆") == [.garlic, .broccoli, .cucumber, .bellPepper, .peas])
        #expect(matches("圆白菜炒肉") == [.cabbage])
        #expect(matches("大白菜炖豆腐") == [.greens, .tofu])
        #expect(matches("玉米粒炒芹菜") == [.corn, .celery])
        #expect(matches("鸡腿、清蒸鱼、南瓜和生菜") == [.chicken, .fish, .pumpkin, .lettuce])
        #expect(matches("杂粮饭配胡萝卜") == [.rice, .carrot])
        #expect(matches("Tomatoes, bell peppers and peas") == [.tomato, .bellPepper, .peas])
        #expect(matches("Garlic, cucumber, carrots and radishes") == [.garlic, .cucumber, .carrot, .radish])
        #expect(matches("Pea soup with black pepper") == [.peas])
    }

    @Test func decorativePileMatchesStickerHome() {
        let expected: Set<FoodSticker> = [.carrot, .bellPepper, .egg, .cucumber, .radish, .garlic,
                                          .eggplant, .tomato, .rice, .broccoli, .peas, .tomatoSketch]
        let pile = StickerPile(stickers: [], size: CGSize(width: 410, height: 848))
        #expect(Set(pile.bodies.map(\.sticker)) == expected)
        #expect(pile.bodies.count == 12)
        for body in pile.bodies {
            let scale: CGFloat = body.sticker == .garlic ? 0.5 : 1
            #expect((51.3...61.7).contains(body.radius / scale))
        }
    }

    @Test func fullDayFitsInShortWindowWithReducedMotion() {
        let stickers = FoodSticker.allCases.filter { $0 != .tomatoSketch }
        var pile = StickerPile(stickers: stickers, size: CGSize(width: 410, height: 770))
        pile.advance(by: 10)
        #expect(pile.bodies.count == stickers.count)
        for body in pile.bodies {
            #expect(body.y >= body.extent && body.y <= pile.size.height - body.extent)
            #expect(body.x >= body.extent && body.x <= pile.size.width - body.extent)
        }
    }

    @Test func stickersFallStayInBoundsAndCanBeLifted() throws {
        let bounds = CGSize(width: 410, height: 848)
        var pile = StickerPile(stickers: FoodSticker.artwork, size: bounds)
        #expect(pile.bodies.allSatisfy { $0.y < 0 })
        pile.advance(by: 4)
        for body in pile.bodies {
            #expect(body.x >= body.extent && body.x <= bounds.width - body.extent)
            #expect(body.y > 0 && body.y <= bounds.height - body.extent)
            #expect(body.angle.isFinite)
        }
        var single = StickerPile(stickers: [.rice], size: bounds)
        single.advance(by: 4)
        let b = single.bodies[0]
        let index = try #require(single.hit(CGPoint(x: b.x, y: b.y)))
        single.advance(by: 1, held: index, target: CGPoint(x: 160, y: 190))
        #expect(abs(single.bodies[0].y - 190) < 1)
        single.advance(by: 3)
        #expect(abs(single.bodies[0].y - b.y) < 1)
    }
}
