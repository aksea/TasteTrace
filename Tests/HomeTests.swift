import Foundation
import Testing
@testable import TasteTrace

@MainActor
struct HomeTests {
    @Test func swipesOpenTodayOrCalendarEvenAfterBrowsingHistory() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Date(timeIntervalSince1970: 1234)
        let model = JournalModel(store: LocalJournal(folder: directory), today: old)
        let flow = JournalFlow()
        let now = Date.now
        let right = try #require(HomeDestination(swipe: CGSize(width: 84, height: -14)))
        flow.openFromHome(right, model: model, now: now)
        #expect(flow.path == [.calendar])
        #expect(model.day == now)
        model.day = old
        flow.journal()
        flow.home()
        let left = try #require(HomeDestination(swipe: CGSize(width: -86, height: 8)))
        flow.openFromHome(left, model: model, now: now)
        #expect(flow.path == [.journal])
        #expect(model.day == now)
        #expect(HomeDestination(swipe: CGSize(width: 50, height: 4)) == nil)
        #expect(HomeDestination(swipe: CGSize(width: 70, height: 115)) == nil)
    }

    @Test func matchingUsesNamesAndDeduplicatesIngredients() {
        let foods = [Food(name: "番茄炒蛋", group: .protein), Food(name: "西红柿", group: .vegetables),
                     Food(name: "米饭", group: .carbs), Food(name: "鸡蛋", group: .protein)]
        #expect(FoodSticker.matching(foods) == [.rice, .tomato, .egg])
        #expect(FoodSticker.matching([]).isEmpty)
        #expect(FoodSticker.matching([Food(name: "燕麦", group: .carbs)]).isEmpty)
        #expect(FoodSticker.matching([Food(name: "鱼香肉丝和胡萝卜", group: .protein)]).isEmpty)
        #expect(Set(FoodSticker.artwork).count == 12)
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
