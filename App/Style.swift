import SwiftUI

enum Palette {
    static let spice = Color(red: 0.77, green: 0.29, blue: 0.115)
    static let paper = Color(red: 1, green: 0.987, blue: 0.97)
    static let ink = Color(red: 0.15, green: 0.117, blue: 0.098)
    static let muted = Color(red: 0.44, green: 0.398, blue: 0.37)
    static let peach = Color(red: 0.982, green: 0.921, blue: 0.875)
    static let line = Color.brown.opacity(0.16)
}

extension Date {
    var clock: String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    var dayLabel: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: self)
        let year = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year) ? "" : "\(parts.year ?? 0)年"
        return "\(year)\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }
}

struct FilledAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(.white).background(Palette.spice, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct PanelHeading: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var body: some View {
        HStack {
            Text(title).font(.system(size: 24, weight: .bold))
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34).background(Palette.line, in: Circle())
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain).accessibilityLabel("关闭")
        }.padding(.horizontal, 20).padding(.top, 12)
    }
}

extension View {
    func journalStyle() -> some View {
        self.foregroundStyle(Palette.ink).tint(Palette.spice)
            .background(Palette.paper.ignoresSafeArea())
            .environment(\.colorScheme, .light)
            .environment(\.locale, Locale(identifier: "zh_CN"))
    }
}

// Use the iOS 17 property wrapper even when the local SDK also exposes a newer
// @State macro that the standalone Command Line Tools do not ship.
typealias ViewState<Value> = SwiftUI.State<Value>
