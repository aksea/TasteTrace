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
                StickerStage(size: size, stickers: stickers, reduceMotion: reduceMotion,
                             showHints: flow.showsHomeHints, open: open)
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

    private func open(_ destination: HomeDestination, swiped: Bool = false) {
        guard flow.path.isEmpty else { return }
        flow.openFromHome(destination, model: model, swiped: swiped)
    }
}

private struct HomeEmblem: View {
    static let centerY: CGFloat = 0.28

    private static let image: CGImage? = {
        guard let url = Bundle.tasteResources.url(forResource: "TasteTrace", withExtension: "png"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? FoodPhoto.decode(data, limit: 320)
    }()

    let size: CGSize

    var body: some View {
        if let image = Self.image {
            let side = min(96, size.width * 0.21, size.height * 0.124)
            Image(decorative: image, scale: 3)
                .resizable()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
                .padding(side * 0.05)
                .background(.white, in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
                .shadow(color: Color(rgb: 0x693E22).opacity(0.12), radius: 7, y: 4)
                .rotationEffect(.degrees(-6))
                .position(x: size.width / 2, y: size.height * Self.centerY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct StickerStage: View {
    private static let images: [FoodSticker: CGImage] = Dictionary(uniqueKeysWithValues:
        FoodSticker.allCases.compactMap { sticker -> (FoodSticker, CGImage)? in
            guard let url = Bundle.tasteResources.url(forResource: sticker.rawValue, withExtension: "png"),
                  let data = try? Data(contentsOf: url), let image = try? FoodPhoto.decode(data, limit: 512)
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
    let showHints: Bool
    let open: (HomeDestination, Bool) -> Void
    @ViewState private var revealCount = 0
    @ViewState private var temporarilyVisible = false
    @ViewState private var pile: StickerPile
    @GestureState private var touch: Touch?

    init(size: CGSize, stickers: [FoodSticker], reduceMotion: Bool,
         showHints: Bool, open: @escaping (HomeDestination, Bool) -> Void) {
        self.showHints = showHints
        self.reduceMotion = reduceMotion
        self.open = open
        let scale = min(size.width / 410, size.height / 770)
        self.scale = scale
        let bounds = CGSize(width: size.width / scale, height: size.height / scale)
        var initial = StickerPile(stickers: stickers, size: bounds)
        if reduceMotion { initial.advance(by: 10) }
        _pile = State(initialValue: initial)
    }

    private var grabbed: Bool {
        if case .sticker = touch { return true }
        return false
    }

    private var hintsVisible: Bool {
        let landed = reduceMotion || pile.elapsed >= 2.1
        return !grabbed && (temporarilyVisible || (showHints && landed))
    }

    private func hint(_ title: String, _ destination: HomeDestination) -> some View {
        let left = destination == .calendar
        let radius: CGFloat = 20
        return Button { open(destination, false) } label: {
            Text(title).tasteFont(13, .medium).tracking(1)
                .foregroundStyle(Color(rgb: 0x49654F))
                .padding(.horizontal, 14).padding(.vertical, 6)
                .padding(left ? .trailing : .leading, 4)
                .frame(minWidth: 62, minHeight: 32)
                .background(Color(rgb: 0xEAF0E7), in: UnevenRoundedRectangle(
                    topLeadingRadius: left ? 0 : radius, bottomLeadingRadius: left ? 0 : radius,
                    bottomTrailingRadius: left ? radius : 0, topTrailingRadius: left ? radius : 0))
                .frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var body: some View {
        ZStack {
            Home.paper
            HomeEmblem(size: CGSize(width: pile.size.width * scale, height: pile.size.height * scale))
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
        .onTapGesture { location in
            guard pile.hit(point(location)) == nil else { return }
            revealCount += 1
        }
        .task(id: revealCount) {
            guard revealCount > 0 else { return }
            temporarilyVisible = true
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            temporarilyVisible = false
        }
        .overlay {
            let width = pile.size.width * scale, height = pile.size.height * scale
            HStack(spacing: 0) {
                hint("日历", .calendar)
                Spacer()
                hint("今日", .today)
            }
            .position(x: width / 2, y: height * HomeEmblem.centerY)
            .opacity(hintsVisible ? 1 : 0)
            .allowsHitTesting(hintsVisible)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: hintsVisible)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 6).updating($touch) { value, state, _ in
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
            open(destination, true)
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
