#if os(iOS)
import AVFoundation
import UIKit

/// AVAudioSession and the system notifications the engine reacts to (docs/03 mục 12, 13). iOS only.
/// Session calls are made on the control queue; notification handlers run on the posting thread and
/// only extract values before handing over to the control queue.
final class AudioSessionController: @unchecked Sendable {
    struct RouteChange {
        let oldDeviceUnavailable: Bool
        let previousHadHeadphones: Bool
        let headphonesNow: Bool
    }

    struct Handlers {
        var interruptionBegan: (_ otherAudioPlaying: Bool) -> Void
        var interruptionEnded: (_ shouldResume: Bool) -> Void
        var routeChanged: (RouteChange) -> Void
        var mediaServicesReset: () -> Void
        var didBecomeActive: () -> Void
        var didEnterBackground: () -> Void
        var thermalStateChanged: (_ serious: Bool) -> Void
    }

    /// Outputs that count as headphones (wired, AirPods, Bluetooth, USB).
    static let headphonePorts: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]

    private let session = AVAudioSession.sharedInstance()
    private var observers: [NSObjectProtocol] = []

    deinit {
        stopObserving()
    }

    /// `.playback`, mode `.default`, `.mixWithOthers` when asked. Does not activate.
    func configure(mixWithOthers: Bool) throws {
        try session.setCategory(.playback, mode: .default, options: mixWithOthers ? [.mixWithOthers] : [])
    }

    func activate() throws {
        try session.setActive(true)
    }

    func deactivate() {
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            EngineLog.session.error("setActive(false) failed: \(String(describing: error), privacy: .public)")
        }
    }

    func setPreferredIOBufferDuration(_ seconds: Double) {
        do {
            try session.setPreferredIOBufferDuration(seconds)
        } catch {
            EngineLog.session.error("setPreferredIOBufferDuration failed: \(String(describing: error), privacy: .public)")
        }
    }

    var isOtherAudioPlaying: Bool { session.isOtherAudioPlaying }

    var isHeadphoneRoute: Bool { Self.hasHeadphones(session.currentRoute) }

    static func hasHeadphones(_ route: AVAudioSessionRouteDescription) -> Bool {
        route.outputs.contains { headphonePorts.contains($0.portType) }
    }

    func startObserving(_ handlers: Handlers) {
        stopObserving()
        let center = NotificationCenter.default
        let session = self.session
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: nil) { note in
            guard let info = note.userInfo, let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            switch type {
            case .began:
                handlers.interruptionBegan(session.isOtherAudioPlaying)
            case .ended:
                let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                handlers.interruptionEnded(AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume))
            @unknown default:
                break
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: nil) { note in
            let info = note.userInfo
            let rawReason = info?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
            let previous = info?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            let change = RouteChange(
                oldDeviceUnavailable: reason == .oldDeviceUnavailable,
                previousHadHeadphones: previous.map { AudioSessionController.hasHeadphones($0) } ?? false,
                headphonesNow: AudioSessionController.hasHeadphones(session.currentRoute)
            )
            handlers.routeChanged(change)
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: nil) { _ in
            handlers.mediaServicesReset()
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            handlers.didBecomeActive()
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
            handlers.didEnterBackground()
        })
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { _ in
            let state = ProcessInfo.processInfo.thermalState
            handlers.thermalStateChanged(state.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
        })
    }

    func stopObserving() {
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
    }
}
#endif
