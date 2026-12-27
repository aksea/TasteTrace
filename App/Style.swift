import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum Palette {
    static let green = Color(rgb: 0x315F45)
    static let paper = Color(rgb: 0xF2F2F2)
    static let ink = Color(rgb: 0x222722)
    static let muted = Color(rgb: 0x626660)
    static let light = Color(rgb: 0xE6EEE3)
    static let row = Color(rgb: 0xF6F7F2)
    static let line = Color(rgb: 0xE0E3DE)
}

extension FoodGroup {
    var color: Color {
        switch self {
        case .carbs: Color(rgb: 0xD6B55F)
        case .protein: Color(rgb: 0x89A77C)
        case .vegetables: Color(rgb: 0x558360)
        }
    }
}

extension Date {
    var clock: String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    var shortDate: String {
        let parts = Calendar.current.dateComponents([.month, .day], from: self)
        return String(format: "%02d-%02d", parts.month ?? 1, parts.day ?? 1)
    }

    var dayLabel: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: self)
        let year = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year) ? "" : "\(parts.year ?? 0)年"
        return "\(year)\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    var mealActionTitle: String {
        Calendar.current.isDateInToday(self) ? "记录一餐" : "补记一餐"
    }

    var mealName: String {
        switch Calendar.current.component(.hour, from: self) {
        case 5..<11: "早餐"
        case 11..<15: "午餐"
        case 17..<22: "晚餐"
        default: "加餐"
        }
    }
}

private struct TasteFont: ViewModifier {
    @ScaledMetric var size: CGFloat
    let weight: Font.Weight
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight))
    }
}

struct FilledAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.tasteFont(16, .semibold)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: 48)
            .foregroundStyle(.white).background(Palette.green, in: Capsule())
            .contentShape(Capsule())
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.74 : 1)
    }
}

struct PanelHeading: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var close: (() -> Void)?
    var body: some View {
        HStack {
            Text(title).tasteFont(24, .bold).minimumScaleFactor(0.78)
            Spacer(minLength: 4)
            Button { if let close { close() } else { dismiss() } } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .medium))
                    .frame(width: 34, height: 34).background(Palette.light, in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭")
        }
    }
}

struct BackHeading: View {
    @Environment(JournalFlow.self) private var flow
    let title: String
    var done: String?
    var action: (() -> Void)?
    var body: some View {
        HStack(spacing: 0) {
            Button { flow.back() } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
            }.accessibilityLabel("返回")
            Text(title).tasteFont(23, .bold).foregroundStyle(Palette.ink)
            Spacer(minLength: 6)
            if let done {
                Button(done) { if let action { action() } else { flow.back() } }
                    .tasteFont(15, .semibold).frame(minHeight: 44)
            }
        }.foregroundStyle(Palette.green)
    }
}

extension View {
    func tasteFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(TasteFont(size: size, weight: weight))
    }

    func card(_ radius: CGFloat = 20, shadow: Bool = true) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius).fill(.white)
                .shadow(color: Color(rgb: 0x404D3D).opacity(shadow ? 0.07 : 0), radius: 9, y: 6)
        }
    }

    func journalStyle() -> some View {
        self.foregroundStyle(Palette.ink).tint(Palette.green)
            .background(Palette.paper.ignoresSafeArea())
            .environment(\.colorScheme, .light)
            .environment(\.locale, Locale(identifier: "zh_CN"))
    }

    func pageInsets() -> some View {
        padding(.horizontal, 20)
            #if os(macOS)
            .padding(.top, 30).padding(.bottom, 24)
            #else
            .padding(.top, 6).padding(.bottom, 8)
            #endif
            .frame(maxWidth: 600, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity)
            .buttonStyle(.plain)
    }

    func pageLayout() -> some View {
        pageInsets().journalStyle()
    }

    func softAction() -> some View {
        tasteFont(14, .medium).foregroundStyle(Palette.green).multilineTextAlignment(.center)
            .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 46)
            .background(Palette.light, in: Capsule()).contentShape(Capsule())
    }
}

// Support Command Line Tools where the newer @State macro isn't installed.
typealias ViewState<Value> = SwiftUI.State<Value>
