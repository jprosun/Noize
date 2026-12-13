// FloatingTabBar (docs/02 mục 4.9): thanh tab nổi cao 66, bo 33, 5 mục chia đều.

import SwiftUI

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    private var bottomInset: CGFloat {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows }
            .flatMap { $0 }
            .first { $0.isKeyWindow }
        return window?.safeAreaInsets.bottom ?? 0
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    guard tab != selection else { return }
                    NoizeHaptics.tap()
                    withAnimation(NoizeMotion.standard) { selection = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).font(.system(size: 23))
                        Text(tab.title).noizeFont(.tabLabel).lineLimit(1)
                    }
                    .foregroundStyle(selected ? NoizeColor.accent : NoizeColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: NoizeSize.tabBarHeight - 10)
                    .background(
                        Capsule().fill(NoizeColor.accent.opacity(selected ? 0.16 : 0))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tab.title)
                .accessibilityValue("Tab \(tab.index + 1) trên \(AppTab.allCases.count)")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(5)
        .frame(height: NoizeSize.tabBarHeight)
        .noizeFloatingSurface(cornerRadius: NoizeRadius.tabBar)
        .padding(.horizontal, 18)
        .padding(.bottom, bottomInset > 0 ? 4 : 12)
    }
}

struct FloatingTabBar_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var tab = AppTab.listen
        var body: some View {
            VStack {
                Spacer()
                FloatingTabBar(selection: $tab)
            }
            .background(AppBackground().ignoresSafeArea())
        }
    }

    static var previews: some View {
        Group {
            Demo().preferredColorScheme(.dark)
            Demo().preferredColorScheme(.light)
        }
    }
}
