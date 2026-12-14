// Chủ sở hữu: lead. Phiên đang chạy của AppModel (R-SES-1: một phiên một lúc).

import Foundation
import NoizeCore

/// Bọc một trong bốn máy trạng thái của noize-core, giữ kiểu cụ thể (SleepSession cần `extend(byMinutes:at:)`).
enum ActiveSession {
    case sleep(SleepSession)
    case pomodoro(PomodoroSession)
    case meditation(MeditationSession)
    case breathing(BreathingSession)

    enum Operation {
        case start, tick, pause, resume, cancel, skipPhase
    }

    var kind: SessionKind {
        switch self {
        case .sleep: return .sleep
        case .pomodoro: return .pomodoro
        case .meditation: return .meditation
        case .breathing: return .breathing
        }
    }

    var isFinished: Bool {
        switch self {
        case .sleep(let machine): return machine.isFinished
        case .pomodoro(let machine): return machine.isFinished
        case .meditation(let machine): return machine.isFinished
        case .breathing(let machine): return machine.isFinished
        }
    }

    func snapshot(now: Date) -> SessionSnapshot {
        switch self {
        case .sleep(let machine): return machine.snapshot(now: now)
        case .pomodoro(let machine): return machine.snapshot(now: now)
        case .meditation(let machine): return machine.snapshot(now: now)
        case .breathing(let machine): return machine.snapshot(now: now)
        }
    }

    mutating func perform(_ operation: Operation, at now: Date) -> [SessionEvent] {
        switch self {
        case .sleep(var machine):
            defer { self = .sleep(machine) }
            return Self.run(operation, on: &machine, at: now)
        case .pomodoro(var machine):
            defer { self = .pomodoro(machine) }
            return Self.run(operation, on: &machine, at: now)
        case .meditation(var machine):
            defer { self = .meditation(machine) }
            return Self.run(operation, on: &machine, at: now)
        case .breathing(var machine):
            defer { self = .breathing(machine) }
            return Self.run(operation, on: &machine, at: now)
        }
    }

    /// "+15 phút" của hẹn giờ ngủ (R-F09-8). Phiên khác: không làm gì.
    mutating func extendSleep(byMinutes minutes: Int, at now: Date) -> [SessionEvent] {
        guard case .sleep(var machine) = self else { return [] }
        defer { self = .sleep(machine) }
        return machine.extend(byMinutes: minutes, at: now)
    }

    private static func run<Machine: SessionMachine>(_ operation: Operation, on machine: inout Machine,
                                                     at now: Date) -> [SessionEvent] {
        switch operation {
        case .start: return machine.start(at: now)
        case .tick: return machine.tick(now: now)
        case .pause: return machine.pause(at: now)
        case .resume: return machine.resume(at: now)
        case .cancel: return machine.cancel(at: now)
        case .skipPhase: return machine.skipPhase(at: now)
        }
    }
}
