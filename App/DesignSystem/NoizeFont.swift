// Kiểu chữ (docs/02 mục 3.4). Dùng: `Text("...").noizeFont(.title1)`.

import SwiftUI

enum NoizeFontRole {
    case display, timer, hz, title1, title2, headline, body, bodyStrong, callout, eyebrow, caption, sectionLabel, tabLabel

    var size: CGFloat {
        switch self {
        case .display: return 104
        case .timer: return 48
        case .hz: return 34
        case .title1: return 30
        case .title2: return 22
        case .headline: return 17
        case .body, .bodyStrong: return 15
        case .callout: return 14
        case .eyebrow: return 13
        case .caption, .sectionLabel: return 12
        case .tabLabel: return 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .display: return .ultraLight
        case .timer: return .light
        case .hz, .title2, .headline, .bodyStrong, .callout, .sectionLabel, .tabLabel: return .semibold
        case .title1: return .bold
        case .eyebrow: return .medium
        case .body, .caption: return .regular
        }
    }

    /// nil = không co theo Dynamic Type.
    var relativeStyle: Font.TextStyle? {
        switch self {
        case .display: return nil
        case .timer, .hz, .title1: return .largeTitle
        case .title2: return .title2
        case .headline: return .headline
        case .body, .bodyStrong, .callout: return .subheadline
        case .eyebrow: return .footnote
        case .caption, .sectionLabel: return .caption
        case .tabLabel: return .caption2
        }
    }

    var tracking: CGFloat {
        switch self {
        case .display: return -4
        case .hz, .title1: return -0.6
        case .sectionLabel: return 0.96
        default: return 0
        }
    }

    var usesMonospacedDigits: Bool {
        switch self {
        case .display, .timer, .hz: return true
        default: return false
        }
    }
}

private struct NoizeFontModifier: ViewModifier {
    let role: NoizeFontRole
    @ScaledMetric private var scaled: CGFloat

    init(role: NoizeFontRole) {
        self.role = role
        _scaled = ScaledMetric(wrappedValue: role.size, relativeTo: role.relativeStyle ?? .body)
    }

    private var font: Font {
        let base = Font.system(size: role.relativeStyle == nil ? role.size : scaled, weight: role.weight, design: .default)
        return role.usesMonospacedDigits ? base.monospacedDigit() : base
    }

    func body(content: Content) -> some View {
        if role == .tabLabel {
            content.font(font).tracking(role.tracking).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } else {
            content.font(font).tracking(role.tracking)
        }
    }
}

extension View {
    /// Áp vai trò chữ của Noize (cỡ co theo Dynamic Type trừ `display`).
    func noizeFont(_ role: NoizeFontRole) -> some View {
        modifier(NoizeFontModifier(role: role))
    }
}
