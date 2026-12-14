// Cài đặt (docs/02 mục 6.8, F16, F18, F19): NavigationStack + Form, mọi thay đổi qua `model.updateSettings`.

import SwiftUI
import NoizeCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// Giá trị tạm khi kéo thanh Giới hạn âm lượng; ghi vào cài đặt khi thả để không ghi file liên tục.
    @State private var maxVolumeDraft: Double = 0.85
    @State private var isDraggingMaxVolume = false

    private static let fadeInOptions: [Double] = [0, 1, 3, 5, 10]
    private static let fadeOutOptions: [Int] = [10, 30, 60, 120, 180, 300, 600]

    var body: some View {
        NavigationStack {
            Form {
                soundSection
                appearanceSection
                purposesSection
                dataSection
                healthSection
                aboutSection
                #if DEBUG
                debugSection
                #endif
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground().ignoresSafeArea())
            .listRowSeparatorTint(NoizeColor.border)
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                        .noizeFont(.bodyStrong)
                        .foregroundStyle(NoizeColor.accent)
                }
            }
        }
        .tint(NoizeColor.accent)
        // Sheet không tự đổi giao diện khi `theme` đổi lúc đang mở; tự áp để đổi ngay (AC-F16-2).
        .preferredColorScheme(preferredScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { maxVolumeDraft = model.settings.maxVolume }
        .onChange(of: model.settings.maxVolume) { newValue in
            if !isDraggingMaxVolume { maxVolumeDraft = newValue }
        }
    }

    private var preferredScheme: ColorScheme? {
        switch model.settings.theme {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    // MARK: - Bind vào cài đặt

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in model.updateSettings { $0[keyPath: keyPath] = newValue } })
    }

    private func commitMaxVolume(_ value: Double) {
        guard abs(value - model.settings.maxVolume) > 0.0001 else { return }
        model.updateSettings { $0.maxVolume = value }
    }

    // MARK: - Âm thanh

    private var soundSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Giới hạn âm lượng").noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                    Spacer()
                    Text(NoizeFormat.percent(maxVolumeDraft))
                        .noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textPrimary)
                }
                NoizeSlider(value: $maxVolumeDraft, range: 0.3...1, step: 0.05,
                            detents: stride(from: 0.4, through: 0.9, by: 0.1).map { $0 },
                            onEditingChanged: { editing in
                                isDraggingMaxVolume = editing
                                if !editing { commitMaxVolume(maxVolumeDraft) }
                            },
                            accessibilityLabel: "Giới hạn âm lượng",
                            valueText: { NoizeFormat.percent($0) })
            }
            .padding(.top, NoizeSpacing.xs)
            .onChange(of: maxVolumeDraft) { newValue in
                if !isDraggingMaxVolume { commitMaxVolume(newValue) }    // điều chỉnh bằng VoiceOver
            }

            SessionMenuPickerRow(title: "To dần khi bắt đầu", selection: binding(\.fadeInSeconds)) {
                ForEach(fadeInChoices, id: \.self) { value in
                    Text(Self.fadeInLabel(value)).tag(value)
                }
            }

            SessionMenuPickerRow(title: "Nhỏ dần mặc định khi hẹn giờ", selection: defaultFadeOutBinding) {
                ForEach(fadeOutChoices, id: \.self) { value in
                    Text(SessionDisplay.fadeLabel(seconds: value)).tag(value)
                }
            }

            SessionToggleRow(title: "Phát cùng nhạc của app khác", isOn: binding(\.mixWithOthers))
        } header: {
            sectionTitle("Âm thanh")
        } footer: {
            sectionFooter("Âm lượng tổng không vượt quá mức giới hạn. Bật “Phát cùng nhạc của app khác” để nghe Noize cùng podcast hay nhạc; khi bật, màn hình khóa có thể không hiện nút điều khiển của Noize.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private var fadeInChoices: [Double] {
        let current = model.settings.fadeInSeconds
        return Self.fadeInOptions.contains(current) ? Self.fadeInOptions : (Self.fadeInOptions + [current]).sorted()
    }

    private static func fadeInLabel(_ seconds: Double) -> String {
        if seconds == 0 { return "Tắt" }
        if seconds == seconds.rounded() { return "\(Int(seconds)) giây" }
        return String(format: "%.1f giây", seconds).replacingOccurrences(of: ".", with: ",")
    }

    private var fadeOutChoices: [Int] {
        SessionDisplay.options(Self.fadeOutOptions, including: Int(model.settings.defaultFadeOutSeconds))
    }

    private var defaultFadeOutBinding: Binding<Int> {
        Binding(
            get: { Int(model.settings.defaultFadeOutSeconds) },
            set: { newValue in model.updateSettings { $0.defaultFadeOutSeconds = Double(newValue) } })
    }

    // MARK: - Giao diện

    private var appearanceSection: some View {
        Section {
            VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
                Text("Giao diện").noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                NoizeSegmentedControl(items: [ThemeChoice.dark, .light, .system], selection: binding(\.theme)) { choice in
                    switch choice {
                    case .dark: return "Tối"
                    case .light: return "Sáng"
                    case .system: return "Theo máy"
                    }
                }
            }
            .padding(.vertical, NoizeSpacing.xs)

            SessionToggleRow(title: "Rung nhẹ khi chạm", isOn: binding(\.haptics))
            SessionToggleRow(title: "Giữ màn hình sáng ở Màn hình ngủ", isOn: binding(\.keepScreenOnInSleepScreen))
        } header: {
            sectionTitle("Giao diện")
        } footer: {
            sectionFooter("Màn hình sáng tốn pin; nên cắm sạc khi ngủ.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    // MARK: - Mục đích

    private var purposesSection: some View {
        Section {
            ForEach(Purpose.allCases, id: \.self) { purpose in
                purposeRow(purpose)
            }
        } header: {
            sectionTitle("Mục đích của bạn")
        } footer: {
            sectionFooter("Bộ nhanh ở tab Nghe xếp theo mục đích bạn chọn.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private func purposeRow(_ purpose: Purpose) -> some View {
        let isSelected = model.settings.purposes.contains(purpose)
        return Button {
            NoizeHaptics.select()
            model.updateSettings { settings in
                if let index = settings.purposes.firstIndex(of: purpose) {
                    settings.purposes.remove(at: index)
                } else {
                    settings.purposes = PurposeInfoLocal.normalized(settings.purposes + [purpose])
                }
            }
        } label: {
            HStack(spacing: NoizeSpacing.sm) {
                SymbolImage(name: PurposeInfoLocal.symbol(purpose), fallback: PurposeInfoLocal.fallbackSymbol(purpose))
                    .font(.system(size: 16))
                    .foregroundStyle(isSelected ? NoizeColor.accent : NoizeColor.textSecondary)
                    .frame(width: 28)
                Text(PurposeInfoLocal.displayName(purpose))
                    .noizeFont(.body)
                    .foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: NoizeSpacing.xs)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NoizeColor.accent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PurposeInfoLocal.displayName(purpose))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Dữ liệu

    private var dataSection: some View {
        Section {
            SettingsBackupRow()
            SettingsRestoreRow()
            HStack {
                Text("Âm của bạn").noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                Spacer()
                Text("\(model.importedSounds.count) file")
                    .noizeFont(.body).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            .frame(minHeight: NoizeSize.hitTarget)
            .accessibilityElement(children: .combine)
            SettingsResetRow()
        } header: {
            sectionTitle("Dữ liệu")
        } footer: {
            sectionFooter("File sao lưu gồm cài đặt và mix đã lưu, không gồm âm bạn đã nhập.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    // MARK: - Sức khỏe

    private var healthSection: some View {
        Section {
            VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
                ForEach(Self.healthNotes, id: \.self) { note in
                    Text(note)
                        .noizeFont(.body)
                        .foregroundStyle(NoizeColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, NoizeSpacing.xs)
            .accessibilityElement(children: .combine)
        } header: {
            sectionTitle("Sức khỏe")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private static let healthNotes = [
        "Nghe lâu nên để âm lượng vừa phải; tai ù hay đau thì dừng lại.",
        "Với trẻ nhỏ: đặt điện thoại xa nôi và mở nhỏ.",
        "Nghiên cứu về binaural và Solfeggio chưa thống nhất.",
        "Noize không phải thiết bị y tế."
    ]

    // MARK: - Về Noize

    private var aboutSection: some View {
        Section {
            HStack {
                Text("Phiên bản").noizeFont(.body).foregroundStyle(NoizeColor.textPrimary)
                Spacer()
                Text(Self.versionText)
                    .noizeFont(.body).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            .frame(minHeight: NoizeSize.hitTarget)
            .accessibilityElement(children: .combine)

            SettingsActionRow(title: "Hiện lại các lời nhắc", systemImage: "info.circle") {
                model.resetHints()
                NoizeHaptics.success()
                model.toast = "Các lời nhắc sẽ hiện lại."
            }
            SettingsActionRow(title: "Xem lại hướng dẫn", systemImage: "questionmark.circle") {
                model.updateSettings { $0.onboardingDone = false }
                dismiss()                                   // RootView tự mở Lần đầu mở
            }
        } header: {
            sectionTitle("Về Noize")
        } footer: {
            sectionFooter("Mọi âm trong Noize được tạo bằng thuật toán ngay trên máy, không dùng file thu âm, nên không lặp vòng và không cần mạng. Âm bạn nhập chỉ nằm trong máy bạn. Noize không thu thập dữ liệu, không quảng cáo, không cần tài khoản.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    // MARK: - Debug

    #if DEBUG
    private var debugSection: some View {
        Section {
            SessionToggleRow(title: "Phiên thử nhanh", isOn: $model.fastSessions)
        } header: {
            sectionTitle("Dành cho lập trình")
        } footer: {
            sectionFooter("Mỗi phút của phiên chỉ dài 1 giây, để thử Pomodoro và thiền nhanh. Áp dụng cho phiên bắt đầu sau khi bật. Chỉ có ở bản Debug.")
        }
        .listRowBackground(NoizeColor.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
    #endif

    // MARK: - Tiêu đề, chú thích nhóm

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .noizeFont(.sectionLabel)
            .foregroundStyle(NoizeColor.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .noizeFont(.caption)
            .foregroundStyle(NoizeColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SettingsView().environmentObject(PreviewData.model(.threeLayersSleep))
            SettingsView().environmentObject(PreviewData.model(.savedMixes)).preferredColorScheme(.light)
        }
    }
}
