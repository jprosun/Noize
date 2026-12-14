// Màn hình ngủ (docs/02 mục 6.6, docs/01 F13): nền đen, đồng hồ đỏ cam mờ, không thanh trạng thái.
// Chạm hiện điều khiển 10 giây; vuốt xuống quá 120 pt hoặc "Thoát" để đóng. RootView phủ view này khi `model.isSleepScreenPresented`.

import SwiftUI
import NoizeCore

struct SleepScreenView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @State private var controlsVisible = false
    @State private var controlsToken = 0
    @State private var hintVisible = true
    /// Giờ hẹn giờ ngủ vừa hết khi màn đang mở (nil = chưa hết).
    @State private var endedAt: Date?
    @State private var sawSleepSession = false
    @State private var savedBrightness: CGFloat?

    private let tint = NoizeColor.sleepRed
    private let clockHeight: CGFloat = 122

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var sleepSession: SessionSnapshot? {
        guard let session = model.session, session.kind == .sleep else { return nil }
        return session
    }

    private var subtitle: String {
        if let session = sleepSession {
            guard let remaining = session.remainingSeconds else { return model.mix.title }
            return "Còn \(ListenText.remainingMinutes(remaining)) phút · \(model.mix.title)"
        }
        if let endedAt, model.session == nil {
            return "Đã hết giờ hẹn · tắt lúc \(Self.timeFormatter.string(from: endedAt))"
        }
        return model.mix.title
    }

    private var showsControls: Bool { controlsVisible || voiceOverEnabled }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack(alignment: .topLeading) {
                Color.black

                TimelineView(.everyMinute) { context in
                    clockCluster(date: context.date, width: width, height: height)
                }

                VStack {
                    Spacer()
                    Text("Chạm để hiện điều khiển · vuốt xuống để thoát")
                        .font(.system(size: 13))
                        .foregroundStyle(tint.opacity(0.28))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 64)
                        .opacity(hintVisible && !controlsVisible ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .frame(width: width, height: height)
                .allowsHitTesting(false)

                VStack {
                    Spacer()
                    SleepScreenControls(isPlaying: model.isPlaying, showsExtend: sleepSession != nil,
                                        onToggle: { touchControls(); model.togglePlay() },
                                        onExtend: { touchControls(); model.extendSession(byMinutes: 15) },
                                        onExit: exit)
                        .padding(.bottom, 120)
                        .opacity(showsControls ? 1 : 0)
                        .allowsHitTesting(showsControls)
                }
                .frame(width: width, height: height)
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { touchControls(reveal: true) }
            .gesture(
                DragGesture(minimumDistance: 20).onEnded { drag in
                    if drag.translation.height > 120 { exit() }
                }
            )
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { exit() }
        .onAppear(perform: begin)
        .onDisappear(perform: end)
        .onChange(of: scenePhase) { phase in
            if phase == .active { dimIfNeeded() } else { restoreBrightness() }
        }
        .onChange(of: model.session?.kind) { kind in
            if kind == .sleep {
                sawSleepSession = true
                endedAt = nil
                SleepScreenDevice.setKeepAwake(model.settings.keepScreenOnInSleepScreen)
            } else if kind == nil && sawSleepSession {
                // R-F13-6: hết giờ hẹn khi màn đang mở → trả lại chế độ tự khóa của máy.
                sawSleepSession = false
                endedAt = Date()
                SleepScreenDevice.setKeepAwake(false)
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { withAnimation(NoizeMotion.controlsAutoHideFade) { hintVisible = false } }
        }
        .task(id: controlsToken) {
            guard controlsVisible, !voiceOverEnabled else { return }
            try? await Task.sleep(nanoseconds: UInt64(NoizeMotion.controlsAutoHideDelay * 1_000_000_000))
            if !Task.isCancelled { withAnimation(NoizeMotion.controlsAutoHideFade) { controlsVisible = false } }
        }
    }

    // MARK: Đồng hồ

    private func clockCluster(date: Date, width: CGFloat, height: CGFloat) -> some View {
        let minute = Int((date.timeIntervalSince1970 / 60).rounded(.down))
        let shift = SleepScreenDevice.burnInShift(forMinute: minute)
        let centerY = height * 0.4
        let time = Self.timeFormatter.string(from: date)
        return ZStack(alignment: .topLeading) {
            Circle()
                .strokeBorder(tint.opacity(0.10), lineWidth: 1)
                .frame(width: 300, height: 300)
                .position(x: width / 2, y: centerY)
                .accessibilityHidden(true)

            Text(time)
                .noizeFont(.display)
                .foregroundStyle(tint.opacity(0.58))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: width - 24, height: clockHeight)
                .position(x: width / 2, y: centerY)
                .accessibilityLabel("Bây giờ là \(time)")

            // Dòng phụ cách đáy đồng hồ 20 pt; vạch tiến độ cách dòng phụ 16 pt.
            VStack(spacing: 0) {
                Color.clear.frame(height: centerY + clockHeight / 2 + 20)
                VStack(spacing: 16) {
                    Text(subtitle)
                        .font(.system(size: 17))
                        .foregroundStyle(tint.opacity(0.42))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 32)
                    if let session = model.session {
                        ZStack(alignment: .leading) {
                            Capsule().fill(tint.opacity(0.15))
                            Capsule().fill(tint.opacity(0.5))
                                .frame(width: 150 * CGFloat(min(1, max(0, session.progress))))
                        }
                        .frame(width: 150, height: 2)
                        .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: width, height: height)
        }
        .frame(width: width, height: height)
        .offset(shift)
    }

    // MARK: Hành động

    private func touchControls(reveal: Bool = false) {
        if reveal { withAnimation(NoizeMotion.controlsAutoHideFade) { controlsVisible = true } }
        controlsToken += 1
    }

    private func exit() {
        model.isSleepScreenPresented = false
    }

    private func begin() {
        sawSleepSession = sleepSession != nil
        SleepScreenDevice.setKeepAwake(model.settings.keepScreenOnInSleepScreen)
        dimIfNeeded()
    }

    private func end() {
        SleepScreenDevice.setKeepAwake(false)
        restoreBrightness()
    }

    private func dimIfNeeded() {
        if savedBrightness == nil { savedBrightness = SleepScreenDevice.dimScreen() }
    }

    private func restoreBrightness() {
        SleepScreenDevice.restoreScreen(to: savedBrightness)
        savedBrightness = nil
    }
}

struct SleepScreenView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SleepScreenView().environmentObject(PreviewData.model(.threeLayersSleep))
            SleepScreenView().environmentObject(PreviewData.model(.empty))
        }
    }
}
