import SwiftUI

enum ProbeTheme {
    static let background = Color(red: 0.043, green: 0.043, blue: 0.052)
    static let card = Color(red: 0.082, green: 0.082, blue: 0.098)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(red: 0.80, green: 0.24, blue: 0.21)
    static let ok = Color(red: 0.42, green: 0.78, blue: 0.52)
    static let warn = Color(red: 0.92, green: 0.68, blue: 0.30)
    static let dim = Color.white.opacity(0.58)
}

struct ProbeCard<Content: View>: View {
    let index: String
    let title: String
    let hint: String
    let content: Content

    init(index: String, title: String, hint: String = "", @ViewBuilder content: () -> Content) {
        self.index = index
        self.title = title
        self.hint = hint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(index)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ProbeTheme.accent)
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }
            if !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(ProbeTheme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ProbeTheme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ProbeTheme.stroke, lineWidth: 1)
        )
    }
}

struct ProbeRow: View {
    let key: String
    let value: String
    var tone: ProbeTone = .normal

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(key)
                .font(.system(size: 13))
                .foregroundStyle(ProbeTheme.dim)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tone.color)
                .multilineTextAlignment(.trailing)
        }
    }
}

enum ProbeTone {
    case normal, ok, warn, error

    var color: Color {
        switch self {
        case .normal: return Color.white.opacity(0.92)
        case .ok: return ProbeTheme.ok
        case .warn: return ProbeTheme.warn
        case .error: return ProbeTheme.accent
        }
    }
}

struct ProbeButton: View {
    let title: String
    var primary: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? (primary ? Color.white : Color.white.opacity(0.88)) : Color.white.opacity(0.3))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(primary ? ProbeTheme.accent.opacity(enabled ? 0.85 : 0.2) : Color.white.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ProbeTheme.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct ProbeNote: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 10))
                .foregroundStyle(ProbeTheme.warn)
                .padding(.top, 2)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(ProbeTheme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ProbeTextBlock: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.white.opacity(0.82))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
