// Lời nhắc một lần khi thêm âm (docs/01 F06, F19): tần số, binaural cần tai nghe, âm quá cao, ru bé.
// AppModel chỉ lưu "Không nhắc lại" (dismissedHints); việc hiện lời nhắc là của giao diện.

import SwiftUI
import NoizeCore

enum SoundHint: String, Identifiable {
    case frequencyInfo, binauralHeadphones, highFrequency, babyDistance

    var id: String { rawValue }

    var message: String {
        switch self {
        case .frequencyInfo:
            return "Âm tần số, binaural và Solfeggio được nhiều người dùng để thư giãn, nhưng chưa có bằng chứng khoa học vững chắc về tác dụng. Noize không phải thiết bị y tế."
        case .binauralHeadphones:
            return "Binaural cần tai nghe: mỗi tai nghe một tần số khác nhau. Ra loa ngoài sẽ không có hiệu ứng."
        case .highFrequency:
            return "Âm trên 8.000 Hz nghe gắt và dễ mỏi tai. Hãy để âm lượng thật nhỏ."
        case .babyDistance:
            return "Khi ru bé, đặt điện thoại cách nôi khoảng 2 m và để âm lượng nhỏ."
        }
    }
}

@MainActor
enum SoundHintCenter {
    /// Lời nhắc đã hiện trong lần mở app này: "Đã hiểu" chỉ tắt tạm, "Không nhắc lại" mới ghi vào settings.
    private static var shownThisLaunch: Set<SoundHint> = []

    /// Lời nhắc cần hiện sau khi vừa thêm một âm vào mix (nil = không có).
    static func hint(afterAdding sound: SoundDefinition, model: AppModel) -> SoundHint? {
        var candidates: [SoundHint] = []
        if sound.needsHeadphones { candidates.append(.binauralHeadphones) }
        if sound.category == "frequency" { candidates.append(.frequencyInfo) }
        if sound.category == "baby" { candidates.append(.babyDistance) }
        for hint in candidates where shouldPresent(hint, model: model) {
            shownThisLaunch.insert(hint)
            return hint
        }
        return nil
    }

    /// Chạm bật/tắt một âm theo id; trả lời nhắc nếu vừa thêm được âm cần nhắc.
    static func toggleLayer(soundID: String, model: AppModel) -> SoundHint? {
        let wasActive = model.isActive(soundID: soundID)
        model.toggleLayer(soundID: soundID)
        guard !wasActive, model.isActive(soundID: soundID), let sound = model.catalog.sound(soundID) else { return nil }
        return hint(afterAdding: sound, model: model)
    }

    /// Lời nhắc âm cao khi tần số vừa vượt 8 000 Hz.
    static func hint(carrierFrom old: Double, to new: Double, model: AppModel) -> SoundHint? {
        guard new > 8_000, old <= 8_000, shouldPresent(.highFrequency, model: model) else { return nil }
        shownThisLaunch.insert(.highFrequency)
        return .highFrequency
    }

    private static func shouldPresent(_ hint: SoundHint, model: AppModel) -> Bool {
        guard model.shouldShowHint(hint.rawValue) else { return false }
        switch hint {
        case .binauralHeadphones:
            // R-F06-8: ra loa ngoài thì nhắc lại mỗi lần thêm binaural.
            return !shownThisLaunch.contains(hint) || !model.isHeadphoneRoute
        default:
            return !shownThisLaunch.contains(hint)
        }
    }
}

private struct SoundHintAlert: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @Binding var hint: SoundHint?

    func body(content: Content) -> some View {
        content.alert("Lưu ý", isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }), presenting: hint) { shown in
            Button("Đã hiểu", role: .cancel) {}
            Button("Không nhắc lại") { model.dismissHint(shown.rawValue) }
        } message: { shown in
            Text(shown.message)
        }
    }
}

extension View {
    /// Hộp thoại lời nhắc một lần ("Đã hiểu", "Không nhắc lại").
    func soundHintAlert(_ hint: Binding<SoundHint?>) -> some View {
        modifier(SoundHintAlert(hint: hint))
    }
}
