// ConfirmButton: nút bấm hỏi xác nhận bằng confirmationDialog trước khi làm việc khó hoàn tác
// (docs/02 mục 4.18). Ví dụ: ConfirmButton(dialogTitle: "Bỏ hết các lớp?", confirmLabel: "Bỏ hết") { model.clearMix() } label: { Text("Xóa hết") }

import SwiftUI

struct ConfirmButton<Label: View>: View {
    let dialogTitle: String
    var message: String?
    var confirmLabel: String
    var cancelLabel: String = "Hủy"
    var isDestructive: Bool = true
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var isPresented = false

    init(dialogTitle: String, message: String? = nil, confirmLabel: String, cancelLabel: String = "Hủy",
         isDestructive: Bool = true, action: @escaping () -> Void,
         @ViewBuilder label: @escaping () -> Label) {
        self.dialogTitle = dialogTitle
        self.message = message
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.isDestructive = isDestructive
        self.action = action
        self.label = label
    }

    var body: some View {
        Button {
            NoizeHaptics.tap()
            isPresented = true
        } label: {
            label()
        }
        .buttonStyle(NoizePressStyle())
        .confirmationDialog(dialogTitle, isPresented: $isPresented, titleVisibility: .visible) {
            Button(confirmLabel, role: isDestructive ? .destructive : nil) { action() }
            Button(cancelLabel, role: .cancel) {}
        } message: {
            if let message { Text(message) }
        }
    }
}

struct ConfirmButton_Previews: PreviewProvider {
    static var previews: some View {
        ConfirmButton(dialogTitle: "Bỏ hết các lớp?", confirmLabel: "Bỏ hết") {
        } label: {
            Text("Xóa hết")
                .noizeFont(.bodyStrong)
                .foregroundStyle(NoizeColor.error)
                .padding(.horizontal, 16)
                .frame(minHeight: NoizeSize.hitTarget)
        }
        .padding()
        .background(AppBackground())
    }
}
