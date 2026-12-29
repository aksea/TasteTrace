import CoreGraphics
import Foundation

enum FoodSticker: String, CaseIterable {
    case rice = "Rice", celery = "Celery", greens = "Greens", chicken = "Chicken"
    case tomato = "Tomato", egg = "Egg", pumpkin = "Pumpkin", lettuce = "Lettuce"
    case fish = "Fish", tofu = "Tofu", cabbage = "Cabbage", radish = "Radish"
    case corn = "Corn", broccoli = "Broccoli", carrot = "Carrot", bellPepper = "BellPepper"
    case cucumber = "Cucumber", garlic = "Garlic", eggplant = "Eggplant", peas = "Peas"
    case tomatoSketch = "TomatoSketch"

    // sticker-home uses 00...10 and 13. The second tomato is decoration only.
    static let artwork: [Self] = [.carrot, .bellPepper, .egg, .cucumber, .radish, .garlic,
                                  .eggplant, .tomato, .rice, .broccoli, .peas, .tomatoSketch]

    private var keywords: [String] {
        switch self {
        case .rice: ["米饭", "白饭", "炒饭", "盖饭", "糙米", "大米", "杂粮饭"]
        case .celery: ["芹菜", "西芹", "香芹"]
        case .greens: ["青菜", "油菜", "上海青", "白菜", "菜心", "娃娃菜"]
        case .chicken: ["鸡肉", "鸡腿", "鸡翅", "鸡胸", "烤鸡", "炸鸡", "白切鸡"]
        case .tomato: ["番茄", "西红柿", "圣女果"]
        case .egg: ["鸡蛋", "煎蛋", "炒蛋", "水煮蛋", "荷包蛋", "蒸蛋", "蛋花"]
        case .pumpkin: ["南瓜", "贝贝瓜"]
        case .lettuce: ["生菜", "莴苣"]
        case .fish: ["鱼"]
        case .tofu: ["豆腐", "豆干"]
        case .cabbage: ["卷心菜", "圆白菜", "包菜", "甘蓝", "椰菜"]
        case .radish: ["萝卜"]
        case .corn: ["玉米"]
        case .broccoli: ["西兰花", "西蓝花"]
        case .carrot: ["胡萝卜"]
        case .bellPepper: ["甜椒", "彩椒", "灯笼椒", "青椒", "黄椒", "红椒"]
        case .cucumber: ["黄瓜", "青瓜"]
        case .garlic: ["蒜"]
        case .eggplant: ["茄子", "茄条", "茄盒", "茄煲"]
        case .peas: ["豌豆", "青豆", "荷兰豆"]
        case .tomatoSketch: []
        }
    }

    private func matches(_ name: String) -> Bool {
        // Only exclude ambiguous words for the affected sticker, e.g. 胡萝卜炒白萝卜 has both.
        let text = switch self {
        case .fish: name.replacingOccurrences(of: "鱼香", with: "")
        case .radish: name.replacingOccurrences(of: "胡萝卜", with: "")
        case .greens: name.replacingOccurrences(of: "圆白菜", with: "")
        default: name
        }
        return keywords.contains { text.contains($0) }
    }

    private func matchesEnglish(_ words: [Substring]) -> Bool {
        switch self {
        case .tomatoSketch: return false
        case .bellPepper:
            return words.contains("bellpepper") || words.contains("bellpeppers")
                || zip(words, words.dropFirst()).contains { $0 == "bell" && ($1 == "pepper" || $1 == "peppers") }
        case .peas: return words.contains("pea") || words.contains("peas")
        case .tomato: return words.contains("tomato") || words.contains("tomatoes")
        case .radish: return words.contains("radish") || words.contains("radishes")
        default:
            let word = rawValue.lowercased()
            return words.contains { $0 == word || $0 == word + "s" }
        }
    }

    static func matching(_ foods: [Food]) -> [Self] {
        let names = foods.map { ($0.name, $0.name.lowercased().split(whereSeparator: { !$0.isLetter })) }
        return allCases.filter { sticker in
            names.contains { name, words in sticker.matches(name) || sticker.matchesEnglish(words) }
        }
    }
}

/// Fixed-step dynamics in the original sticker-home layout's logical points.
struct StickerPile {
    struct Body {
        let sticker: FoodSticker
        let radius, spawn: CGFloat
        var x, y, vx, vy, angle, spin: CGFloat
        var supported = false
        var entered = false
        var extent: CGFloat { radius * 1.27 }
    }

    let size: CGSize
    private(set) var bodies: [Body]
    private(set) var elapsed: CGFloat = 0
    private var remainder: CGFloat = 0
    static let step: CGFloat = 1 / 120

    init(stickers: [FoodSticker], size: CGSize) {
        self.size = size
        let stickers = stickers.isEmpty ? FoodSticker.artwork : stickers
        // Match the 410-point preview. Keep a large day's pile clear of the home controls.
        let count = FoodSticker.artwork.count
        let density = sqrt(CGFloat(count) / CGFloat(max(stickers.count, count)))
        let width = min(size.width, 410) * density
        bodies = stickers.shuffled().enumerated().map { index, sticker in
            let scale: CGFloat = sticker == .garlic ? 0.5 : 1
            let radius = CGFloat.random(in: 0.1152...0.13824) * width * 1.08675 * scale
            let inset = radius * 1.27
            return Body(sticker: sticker, radius: radius, spawn: CGFloat(index) * 0.025 + .random(in: 0...0.18),
                        x: .random(in: inset...(size.width - inset)), y: -inset - .random(in: 0...180),
                        vx: .random(in: -65...65), vy: .random(in: 10...65),
                        angle: .random(in: -0.6...0.6), spin: .random(in: -2.2...2.2))
        }
    }

    func hit(_ point: CGPoint) -> Int? {
        bodies.lastIndex { body in
            elapsed >= body.spawn && hypot(body.x - point.x, body.y - point.y) <= body.extent + 5
        }
    }

    mutating func advance(by seconds: CGFloat, held: Int? = nil, target: CGPoint = .zero) {
        remainder += seconds
        while remainder >= Self.step {
            remainder -= Self.step
            tick(held: held, target: target)
        }
    }

    private mutating func tick(held: Int?, target: CGPoint) {
        let dt = Self.step
        elapsed += dt
        for i in bodies.indices where elapsed >= bodies[i].spawn {
            var b = bodies[i]
            if held == i {
                let x = min(size.width - b.extent, max(b.extent, target.x))
                let y = min(size.height - b.extent, max(b.extent, target.y))
                b.vx = max(-1500, min(1500, (x - b.x) * 48))
                b.vy = max(-1500, min(1500, (y - b.y) * 48))
                b.spin = b.vx * 0.002
                b.supported = false
            } else {
                b.vy += 1650 * dt
            }
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.angle += b.spin * dt
            b.vx *= 0.999
            b.spin *= 0.995
            if b.x < b.extent || b.x > size.width - b.extent {
                let left = b.x < b.extent
                b.x = left ? b.extent : size.width - b.extent
                b.vx = abs(b.vx) * (left ? 0.43 : -0.43)
                if !b.supported { b.spin += left ? 0.12 : -0.12 }
            }
            if b.y >= b.extent { b.entered = true }
            if b.entered && b.y < b.extent {
                b.vy = abs(b.vy) * 0.32
            }
            if b.y > size.height - b.extent {
                b.y = size.height - b.extent
                b.supported = true
                b.spin = 0
                if b.vy > 0 { b.vy *= -0.34 }
                if abs(b.vy) < 24 { b.vy = 0 }
                b.vx *= 0.94
            }
            bodies[i] = b
        }

        // A few passes distribute the contact impulse through the resting pile.
        for _ in 0..<3 {
            for i in bodies.indices where elapsed >= bodies[i].spawn {
                var a = bodies[i]
                for j in (i + 1)..<bodies.count where elapsed >= bodies[j].spawn {
                    Self.collide(&a, &bodies[j], heldA: i == held, heldB: j == held)
                }
                a.x = max(a.extent, min(size.width - a.extent, a.x))
                a.y = min(size.height - a.extent, a.y)
                if a.entered { a.y = max(a.extent, a.y) }
                bodies[i] = a
            }
        }
    }

    private static func collide(_ a: inout Body, _ b: inout Body, heldA: Bool, heldB: Bool) {
        let dx = b.x - a.x, dy = b.y - a.y
        let distance = hypot(dx, dy), contact = a.radius + b.radius
        guard distance < contact else { return }
        let nx = distance < 0.001 ? 1 : dx / distance
        let ny = distance < 0.001 ? 0 : dy / distance
        if ny > 0.2 && b.supported { a.supported = true; a.spin = 0 }
        if ny < -0.2 && a.supported { b.supported = true; b.spin = 0 }
        let ma = a.radius * a.radius, mb = b.radius * b.radius
        let shareA: CGFloat = heldA ? 0 : heldB ? 1 : mb / (ma + mb)
        let shareB = 1 - shareA
        let correction = (contact - distance + 0.05) * 0.82
        a.x -= nx * correction * shareA
        a.y -= ny * correction * shareA
        b.x += nx * correction * shareB
        b.y += ny * correction * shareB
        let relative = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
        guard relative < 0 else { return }
        let impulse = -1.27 * relative
        a.vx -= impulse * shareA * nx
        a.vy -= impulse * shareA * ny
        b.vx += impulse * shareB * nx
        b.vy += impulse * shareB * ny
        let spin = max(-0.3, min(0.3, ((b.vy - a.vy) * nx - (b.vx - a.vx) * ny) * 0.0015))
        if !a.supported { a.spin += spin }
        if !b.supported { b.spin -= spin }
    }
}
