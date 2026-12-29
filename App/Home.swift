import SwiftUI

enum HomeDestination: Equatable {
    case today, calendar, settings

    init?(swipe delta: CGSize) {
        guard abs(delta.width) >= 52, abs(delta.width) > abs(delta.height) * 1.4 else { return nil }
        self = delta.width > 0 ? .settings : .calendar
    }
}

struct Home: View {
    static let paper = Color.white
    let today: Date
    @Environment(JournalFlow.self) private var flow
    @Environment(JournalModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var pull: CGFloat = 0

    var body: some View {
        let foods = model.meals.on(today).flatMap { model.intake($0).foods }
        let matches = FoodSticker.matching(foods)
        GeometryReader { proxy in
            let size = proxy.size
            let scale = min(size.width / 410, size.height / 800, 1.25)
            if scale > 0 {
                ZStack {
                    // Only touches starting on this layer can navigate. Stickers own their entire drag.
                    controls(size: size, scale: scale, top: max(proxy.safeAreaInsets.top, 55 * scale))
                    Stickers(size: size, scale: scale, matches: matches, reduceMotion: reduceMotion)
                        .id(size.width).id(size.height).id(matches).id(reduceMotion)
                }.clipped()
            }
        }
        .ignoresSafeArea(.container)
        .background(Self.paper.ignoresSafeArea())
    }

    private func controls(size: CGSize, scale: CGFloat, top: CGFloat) -> some View {
        let expanded = abs(pull) > 18
        return ZStack {
            Self.paper
            Text("TasteTrace").tasteFont(29 * scale, .bold).foregroundStyle(Palette.green)
                .position(x: expanded ? size.width / 2 : 112 * scale,
                          y: expanded ? size.height * 0.298 : top + 26 * scale)
                .accessibilityAddTraits(.isHeader)
            Button { open(.today) } label: {
                Text(tr("今日饮食", "Today’s meals")).tasteFont((AppLanguage.current == .english ? 24 : 29) * scale, .bold)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width: (expanded ? 202 : 213) * scale, height: max(54, (expanded ? 78 : 81) * scale))
                    .foregroundStyle(.white)
                    .background(Palette.green, in: RoundedRectangle(cornerRadius: (expanded ? 30 : 20) * scale))
                    .contentShape(Rectangle())
            }
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityHint(tr("向右滑动打开设置，向左滑动打开历史记录", "Swipe right for settings or left for history."))
            .position(x: size.width / 2, y: size.height * 0.399)
            edgeCard(.settings, scale: scale, size: size, top: top)
            edgeCard(.calendar, scale: scale, size: size, top: top)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 12)
            .updating($pull) { drag, state, _ in
                let delta = drag.translation
                state = abs(delta.width) > abs(delta.height) * 1.4 ? delta.width : 0
            }
            .onEnded { drag in
                if let destination = HomeDestination(swipe: drag.translation) { open(destination) }
            })
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: expanded)
    }

    private func edgeCard(_ destination: HomeDestination, scale: CGFloat, size: CGSize, top: CGFloat) -> some View {
        let left = destination == .settings
        let title = left ? tr("设置", "Settings") : tr("历史记录", "History")
        let distance = left ? pull : -pull
        let shown = distance > 18
        let width = max(58, (shown ? (left ? 132 : 174) : 63) * scale)
        let height = max(78, 84 * scale)
        let corner: UnitPoint = left ? .topTrailing : .topLeading
        return Button { open(destination) } label: {
            HStack(spacing: 5) {
                if !left && !shown { Image(systemName: "chevron.compact.left").font(.system(size: 15)) }
                Image(systemName: left ? "gearshape" : "calendar.badge.clock")
                if shown { Text(title).lineLimit(1).minimumScaleFactor(0.7) }
                if left && !shown { Image(systemName: "chevron.compact.right").font(.system(size: 15)) }
            }
            .font(.system(size: (shown ? 23 : 20) * scale, weight: .semibold))
            .foregroundStyle(Color(rgb: left ? 0x606C62 : 0x746B3F))
            .frame(width: width, height: height)
            .background(alignment: left ? .topTrailing : .topLeading) {
                RoundedRectangle(cornerRadius: 24 * scale)
                    .fill(Color(rgb: left ? 0xEFF3EE : 0xFAF7EF))
                    .frame(width: 310 * scale, height: size.height)
                    .shadow(color: .black.opacity(0.09), radius: 6, y: 5)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .keyboardShortcut(left ? .leftArrow : .rightArrow, modifiers: [])
        .accessibilityLabel(title)
        .rotationEffect(.degrees(left ? 18 : -18), anchor: corner)
        .position(x: left ? width / 2 + 7 : size.width - width / 2 - 7,
                  y: top + (shown ? 40 : 128) * scale)
        .opacity(distance < -18 ? 0 : 1)
    }

    private func open(_ destination: HomeDestination) {
        flow.openFromHome(destination, model: model)
    }
}

private struct Stickers: View {
    private static let images = Dictionary(uniqueKeysWithValues:
        FoodSticker.allCases.compactMap { sticker -> (FoodSticker, CGImage)? in
            guard let url = Bundle.tasteResources.url(forResource: sticker.rawValue, withExtension: "png"),
                  let data = try? Data(contentsOf: url), let image = try? FoodPhoto.decode(data, limit: 512)
            else { return nil }
            return (sticker, image)
        }
    )

    private struct Grab {
        let index: Int
        let origin: CGPoint
        var target: CGPoint
    }

    let scale: CGFloat
    let reduceMotion: Bool
    @ViewState private var pile: StickerPile
    @GestureState private var grab: Grab?

    init(size: CGSize, scale: CGFloat, matches: [FoodSticker], reduceMotion: Bool) {
        // Leave room for the central meals button above the twelve larger drawings.
        let stickerScale = min(scale, size.height / 960)
        self.scale = stickerScale
        self.reduceMotion = reduceMotion
        let bounds = CGSize(width: size.width / stickerScale, height: (size.height - 35 * scale) / stickerScale)
        var initial = StickerPile(stickers: matches, size: bounds)
        if reduceMotion { initial.advance(by: 10) }
        _pile = State(initialValue: initial)
    }

    var body: some View {
        ZStack {
            ForEach(pile.bodies.indices, id: \.self) { index in
                let body = pile.bodies[index]
                if pile.elapsed >= body.spawn, let image = Self.images[body.sticker] {
                    let side = body.extent * 2 * scale
                    Image(decorative: image, scale: 3).resizable().scaledToFit()
                        .frame(width: side, height: side)
                        .rotationEffect(.radians(body.angle))
                        .contentShape(Circle().inset(by: -6))
                        .gesture(drag(index))
                        .position(x: body.x * scale, y: body.y * scale)
                        .zIndex(grab?.index == index ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
        .task(id: grab?.index) {
            // Restart on pickup and release. Stop ticking once the pile has settled.
            let end = pile.elapsed + (reduceMotion ? 1.5 : 4)
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled && (grab != nil || pile.elapsed < end) {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                pile.advance(by: min(0.05, now - previous), held: grab?.index, target: grab?.target ?? .zero)
                previous = now
            }
        }
    }

    private func drag(_ index: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($grab) { drag, state, _ in
                let body = pile.bodies[index]
                let origin = state?.origin ?? CGPoint(x: body.x, y: body.y)
                let target = CGPoint(x: origin.x + drag.translation.width / scale,
                                     y: origin.y + drag.translation.height / scale)
                state = Grab(index: index, origin: origin, target: target)
            }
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
