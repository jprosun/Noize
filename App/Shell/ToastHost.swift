// ToastHost (docs/02 mục 4.11): thông báo nhỏ đọc `model.toast`, và toast hoàn tác theo `model.undoLabel`.

import SwiftUI
import UIKit

struct ToastHost: View {
    @EnvironmentObject private var model: AppModel

    private struct Item: Equatable {
        let text: String
        let showsUndo: Bool
    }

    @State private var item: Item?
    @State private var dismissTask: Task<Void, Never>?

    var body: some View {
        VStack {
            if let item {
                HStack(spacing: 14) {
                    Text(item.text)
                        .accessibilityIdentifier("toast.text")
                        .noizeFont(.bodyStrong)
                        .foregroundStyle(NoizeColor.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if item.showsUndo {
                        Button {
                            NoizeHaptics.tap()
                            model.undo()
                            dismiss()
                        } label: {
                            Text("Hoàn tác")
                                .noizeFont(.bodyStrong)
                                .foregroundStyle(NoizeColor.accent)
                                .frame(minHeight: NoizeSize.hitTarget - 12)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("toast.undo")
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .frame(maxWidth: 340)
                .noizeFloatingSurface(cornerRadius: 14)
                .transition(.move(edge: .top).combined(with: .opacity))
                .gesture(
                    DragGesture(minimumDistance: 8).onEnded { drag in
                        if drag.translation.height < -10 { dismiss() }
                    }
                )
                .id(item.text)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .onChange(of: model.toast) { newValue in
            if let newValue { show(Item(text: newValue, showsUndo: false), seconds: 2.5) }
        }
        .onChange(of: model.undoLabel) { newValue in
            if let newValue { show(Item(text: newValue, showsUndo: true), seconds: 5) }
        }
    }

    private func show(_ new: Item, seconds: Double) {
        // QA-005: Lần đầu mở phủ toàn màn; toast "Đã chuyển sang…" từ bước 2 không được đè lên đầu trang bước 3.
        guard model.settings.onboardingDone else {
            if model.toast != nil { model.toast = nil }
            return
        }
        dismissTask?.cancel()
        withAnimation(NoizeMotion.toastIn) { item = new }
        UIAccessibility.post(notification: .announcement, argument: new.text)
        dismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { dismiss() }
        }
    }

    private func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(NoizeMotion.toastOut) { item = nil }
        if model.toast != nil { model.toast = nil }
    }
}

struct ToastHost_Previews: PreviewProvider {
    static var previews: some View {
        let model = PreviewData.model(.threeLayersSleep)
        ToastHost()
            .environmentObject(model)
            .background(AppBackground().ignoresSafeArea())
            .onAppear { model.toast = "Đã lưu “Ngủ sâu”" }
    }
}
