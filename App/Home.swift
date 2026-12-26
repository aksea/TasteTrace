import SwiftUI
import ImageIO

struct Home: View {
    @Environment(JournalFlow.self) private var flow
    @Environment(JournalModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var settled = false

    // Centres in the 410 × 848 design. PNG exports are trimmed to each glyph's ink.
    private struct Sticker {
        let name: String
        let x, y, width: CGFloat
        let image: CGImage?

        init(name: String, x: CGFloat, y: CGFloat, width: CGFloat) {
            self.name = name
            self.x = x
            self.y = y
            self.width = width
            image = Bundle.tasteResources.url(forResource: name, withExtension: "png")
                .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        }
    }
    private static let stickers = [
        Sticker(name: "Rice", x: 264.5, y: 748, width: 85),
        Sticker(name: "Corn", x: 171.5, y: 716.5, width: 82),
        Sticker(name: "Greens", x: 361, y: 703, width: 63.33),
        Sticker(name: "Broccoli", x: 60.5, y: 707, width: 83.67),
        Sticker(name: "Egg", x: 283, y: 621, width: 58.67),
        Sticker(name: "Tomato", x: 151, y: 564.5, width: 97.33)
    ]

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let scale = min(w / 410, h / 760)
            ZStack {
                Color.white.ignoresSafeArea()
                Text("TasteTrace").tasteFont(30, .bold)
                    .foregroundStyle(Palette.green).position(x: w / 2, y: h * 0.28)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 0) {
                    Button("向右滑 · 过往日历") { openCalendar() }
                        .accessibilityLabel("打开过往日历")
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        .frame(maxWidth: .infinity)
                    Button("向左滑 · 今日记录") { openJournal() }
                        .accessibilityLabel("打开今日记录")
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        .frame(maxWidth: .infinity)
                }
                .tasteFont(13).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center).buttonStyle(HomeLink())
                .frame(width: min(w - 16, 490)).position(x: w / 2, y: h * 0.40)
                ForEach(Array(Self.stickers.enumerated()), id: \.element.name) { i, sticker in
                    if let image = sticker.image {
                        Image(decorative: image, scale: 3)
                            .resizable().scaledToFit().frame(width: sticker.width * scale)
                            .position(x: w / 2 + (sticker.x - 205) * scale, y: h - (848 - sticker.y) * scale)
                            .offset(y: settled || reduceMotion ? 0 : -h)
                            .animation(reduceMotion ? nil : .spring(duration: 0.66, bounce: 0.22)
                                .delay(0.045 * Double(i)), value: settled)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { gesture in
                let d = gesture.translation
                guard abs(d.width) > 60, abs(d.width) > 1.6 * abs(d.height) else { return }
                if d.width > 0 { openCalendar() } else { openJournal() }
            })
            .onAppear { settled = true }
        }
        .background(.white)
    }

    private func openJournal() {
        model.day = .now
        flow.journal()
    }

    private func openCalendar() { flow.path = [.calendar] }
}

private struct HomeLink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
            .foregroundStyle(configuration.isPressed ? Palette.green : Palette.muted)
            .background(configuration.isPressed ? Palette.light : .clear, in: Capsule())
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
