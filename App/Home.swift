import SwiftUI

enum HomeDestination {
    case today, calendar

    init?(swipe delta: CGSize) {
        guard abs(delta.width) >= 52, abs(delta.width) > abs(delta.height) * 1.4 else { return nil }
        self = delta.width < 0 ? .today : .calendar
    }
}

struct Home: View {
    static let paper = Color(rgb: 0xFFFCF7)
    let today: Date
    @Environment(JournalFlow.self) private var flow
    @Environment(JournalModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let foods = model.meals.on(today).flatMap { model.intake($0).foods }
        let matches = FoodSticker.matching(foods)
        let stickers = matches.isEmpty ? FoodSticker.artwork : matches
        GeometryReader { proxy in
            let size = proxy.size
            if size.width > 0 && size.height > 0 {
                StickerStage(size: size, stickers: stickers, reduceMotion: reduceMotion, open: open)
                    .id(size.width).id(size.height).id(stickers).id(reduceMotion)
            }
        }
        .background(Self.paper.ignoresSafeArea())
        .background {
            Group {
                Button("今日记录") { open(.today) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("过往日历") { open(.calendar) }.keyboardShortcut(.rightArrow, modifiers: [])
            }.opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(matches.isEmpty ? "食物贴纸" : "今天记录了" + foods.map(\.name).joined(separator: "、"))
        .accessibilityHint("轻点两下打开今日记录，或使用操作菜单查看过往日历。")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(.today) }
        .accessibilityAction(named: "今日记录") { open(.today) }
        .accessibilityAction(named: "过往日历") { open(.calendar) }
    }

    private func open(_ destination: HomeDestination) {
        flow.openFromHome(destination, model: model)
    }
}

private struct StickerStage: View {
    private static let images: [FoodSticker: CGImage] = Dictionary(uniqueKeysWithValues:
        FoodSticker.allCases.compactMap { sticker -> (FoodSticker, CGImage)? in
            guard let url = Bundle.tasteResources.url(forResource: sticker.rawValue, withExtension: "png"),
                  let data = try? Data(contentsOf: url), let image = try? FoodPhoto.decode(data, limit: 448)
            else { return nil }
            return (sticker, image)
        }
    )

    private enum Touch {
        case swipe
        case sticker(Int, CGPoint)
    }

    let scale: CGFloat
    let reduceMotion: Bool
    let open: (HomeDestination) -> Void
    @ViewState private var pile: StickerPile
    @GestureState private var touch: Touch?

    init(size: CGSize, stickers: [FoodSticker], reduceMotion: Bool, open: @escaping (HomeDestination) -> Void) {
        self.reduceMotion = reduceMotion
        self.open = open
        let scale = min(size.width / 410, size.height / 540)
        self.scale = scale
        let bounds = CGSize(width: size.width / scale, height: size.height / scale)
        var initial = StickerPile(stickers: stickers, size: bounds)
        if reduceMotion { initial.advance(by: 4) }
        _pile = State(initialValue: initial)
    }

    private var grabbed: Bool {
        if case .sticker = touch { return true }
        return false
    }

    var body: some View {
        ZStack {
            Home.paper
            ForEach(pile.bodies, id: \.sticker) { body in
                if pile.elapsed >= body.spawn, let image = Self.images[body.sticker] {
                    let width = body.extent * 2 * scale
                    Image(decorative: image, scale: 3).resizable().scaledToFit()
                        .frame(width: width, height: width).rotationEffect(.radians(body.angle))
                        .position(x: body.x * scale, y: body.y * scale)
                        .allowsHitTesting(false)
                }
            }
        }
        .clipped().contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 6).updating($touch) { value, state, _ in
            if state == nil {
                // Horizontal swipes work even if the user's finger lands on a sticker.
                let delta = value.translation
                if !reduceMotion, abs(delta.height) > abs(delta.width),
                   let index = pile.hit(point(value.startLocation)) {
                    state = .sticker(index, point(value.location))
                } else {
                    state = .swipe
                }
            } else if case let .sticker(index, _) = state {
                state = .sticker(index, point(value.location))
            }
        }.onEnded { value in
            guard !grabbed, let destination = HomeDestination(swipe: value.translation) else { return }
            open(destination)
        })
        .task(id: grabbed) {
            guard !reduceMotion else { return }
            var previous = ProcessInfo.processInfo.systemUptime
            let end = pile.elapsed + 4
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                let dt = min(0.05, now - previous)
                previous = now
                var next = pile
                if case let .sticker(index, target) = touch {
                    next.advance(by: dt, held: index, target: target)
                } else {
                    next.advance(by: dt)
                }
                pile = next
                if !grabbed && next.elapsed >= end { return }
            }
        }
    }

    private func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x / scale, y: p.y / scale)
    }
}

extension Bundle {
    static var tasteResources: Bundle {
        #if SWIFT_PACKAGE
        .module
        #else
        .main
        #endif
    }
}
