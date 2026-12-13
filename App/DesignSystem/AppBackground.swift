// Nền gradient + hai quầng sáng (docs/02 mục 3.6). Mọi màn hình, kể cả nội dung sheet:
// `AppBackground().ignoresSafeArea()` làm nền.

import SwiftUI

struct AppBackground: View {
    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack {
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: NoizeColor.bgTop, location: 0),
                        .init(color: NoizeColor.bgMid, location: 0.6),
                        .init(color: NoizeColor.bgBottom, location: 1)
                    ]),
                    startPoint: .top, endPoint: .bottom)
                RadialGradient(
                    colors: [NoizeColor.glowTop, .clear],
                    center: UnitPoint(x: 0.5, y: -0.08),
                    startRadius: 0, endRadius: height * 0.62)
                RadialGradient(
                    colors: [NoizeColor.glowBottom, .clear],
                    center: .bottomTrailing,
                    startRadius: 0, endRadius: height * 0.45)
            }
            .frame(width: proxy.size.width, height: height)
        }
        .accessibilityHidden(true)
    }
}

struct AppBackground_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            AppBackground().ignoresSafeArea().preferredColorScheme(.dark)
            AppBackground().ignoresSafeArea().preferredColorScheme(.light)
        }
    }
}
