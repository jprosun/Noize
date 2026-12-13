import Foundation
@testable import NoizeCore

let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)   // số nguyên: cộng bội của 0,25 giây không sai số

/// Mô phỏng AppModel: gọi `tick` 4 lần mỗi giây theo thời gian giả lập và ghi lại sự kiện, chuông, nhỏ dần đang hẹn.
final class Sim<M: SessionMachine> {
    var machine: M
    private(set) var t: Double = 0
    private(set) var log: [(t: Double, event: SessionEvent)] = []
    /// Chuông còn hiệu lực (chưa bị hủy trước khi kêu), thời điểm tuyệt đối tính từ lúc bắt đầu.
    private(set) var bells: [(time: Double, strikes: Int, kind: BellKind)] = []
    private(set) var fade: (start: Double, duration: Double)?
    private(set) var finishedAt: Double?

    init(_ machine: M) { self.machine = machine }

    var now: Date { t0.addingTimeInterval(t) }
    var events: [SessionEvent] { log.map(\.event) }
    var snapshot: SessionSnapshot { machine.snapshot(now: now) }

    private func record(_ events: [SessionEvent]) {
        for event in events {
            log.append((t, event))
            switch event {
            case .scheduleBell(let kind, let strikes, let after): bells.append((t + after, strikes, kind))
            case .cancelBells: bells.removeAll { $0.time > t }
            case .scheduleFadeOut(let after, let duration): fade = (t + after, duration)
            case .cancelFadeOut: fade = nil
            case .finished: if finishedAt == nil { finishedAt = t }
            default: break
            }
        }
    }

    func start() { record(machine.start(at: now)) }
    func pause() { record(machine.pause(at: now)) }
    func resume() { record(machine.resume(at: now)) }
    func cancel() { record(machine.cancel(at: now)) }
    func skip() { record(machine.skipPhase(at: now)) }

    /// Chạy tới thời điểm `target` (giây từ lúc bắt đầu) với nhịp tick 0,25 giây.
    func advance(to target: Double, step: Double = 0.25) {
        while t + step <= target + 1e-9 {
            t += step
            record(machine.tick(now: now))
        }
        if t < target - 1e-9 {
            t = target
            record(machine.tick(now: now))
        }
    }

    /// Nhảy thẳng tới `target` chỉ với một lần tick (mô phỏng app ở nền tick thưa).
    func jump(to target: Double) {
        t = target
        record(machine.tick(now: now))
    }

    func labels() -> [String] {
        events.compactMap { if case .phaseChanged(let label) = $0 { return label } else { return nil } }
    }

    func cues() -> [BreathPhase] {
        events.compactMap { if case .breathCue(let phase) = $0 { return phase } else { return nil } }
    }
}
