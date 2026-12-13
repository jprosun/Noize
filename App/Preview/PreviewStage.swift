// Khung dùng chung cho Preview: nền Noize + lề, tối hoặc sáng.

import SwiftUI

struct PreviewStage<Content: View>: View {
    var scheme: ColorScheme = .dark
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground().ignoresSafeArea())
            .preferredColorScheme(scheme)
    }
}
