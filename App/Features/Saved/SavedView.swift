// Tab Đã lưu (docs/02 mục 6.7): danh sách mix của bạn (vuốt Xóa/Sửa, kéo sắp xếp) và gợi ý theo mục đích.
// Cả trang là một List để dùng được swipeActions và onMove; các hàng không phải mix tự vẽ nền.

import SwiftUI
import NoizeCore

struct SavedView: View {
    @EnvironmentObject private var model: AppModel
    @SceneStorage("ui.tab") private var tabRaw: String = AppTab.listen.rawValue
    @State private var editMode: EditMode = .inactive
    @State private var sheetMode: SaveMixSheet.Mode?

    private var plainRowInsets: EdgeInsets {
        EdgeInsets(top: 0, leading: NoizeSpacing.screen, bottom: 0, trailing: NoizeSpacing.screen)
    }

    var body: some View {
        GeometryReader { proxy in
            list(bottomPadding: ListenTabInset.bottomPadding(measuredSafeBottom: proxy.safeAreaInsets.bottom,
                                                             showsMiniPlayer: !model.mix.layers.isEmpty))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(AppBackground().ignoresSafeArea())
        .sheet(item: $sheetMode) { mode in
            SaveMixSheet(mode: mode)
        }
        .onChange(of: model.savedMixes.isEmpty) { isEmpty in
            if isEmpty { editMode = .inactive }
        }
    }

    private func list(bottomPadding: CGFloat) -> some View {
        List {
            header.plainRow(insets: plainRowInsets)

            Group {
                if model.savedMixes.count > 1 {
                    SectionHeader("Của bạn", actionTitle: editMode.isEditing ? "Xong" : "Sắp xếp") {
                        withAnimation(NoizeMotion.standard) { editMode = editMode.isEditing ? .inactive : .active }
                    }
                } else {
                    SectionHeader("Của bạn")
                }
            }
            .plainRow(insets: plainRowInsets)

            if model.savedMixes.isEmpty {
                SavedEmptyView { goToTab(.library) }
                    .plainRow(insets: plainRowInsets)
            } else {
                ForEach(model.savedMixes) { saved in
                    SavedMixRow(saved: saved, isEditing: editMode.isEditing)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: NoizeSpacing.screen, bottom: 4, trailing: NoizeSpacing.screen))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                model.deleteSaved(id: saved.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                sheetMode = .edit(saved)
                            } label: {
                                Label("Sửa", systemImage: "pencil")
                            }
                            // Màu đặc (accent sáng) để chữ trắng của nút vuốt đủ tương phản ở cả hai giao diện.
                            .tint(Color(hex: "#4F5BD5"))
                        }
                        .contextMenu {
                            Button { sheetMode = .edit(saved) } label: { Label("Sửa", systemImage: "pencil") }
                            Button { model.overwriteSaved(id: saved.id) } label: {
                                Label("Cập nhật bằng mix hiện tại", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .disabled(model.mix.layers.isEmpty)
                            Button(role: .destructive) { model.deleteSaved(id: saved.id) } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                }
                .onMove { source, destination in
                    model.moveSaved(from: source, to: destination)
                }
            }

            SectionHeader("Gợi ý").plainRow(insets: plainRowInsets)

            ForEach(SavedText.purposeOrder(selected: model.settings.purposes), id: \.self) { purpose in
                let scenes = model.scenes.filter { $0.purpose == purpose }
                if !scenes.isEmpty {
                    SavedSceneGroup(title: SavedText.groupTitle(purpose), scenes: scenes)
                        .plainRow(insets: EdgeInsets())
                }
            }

            Color.clear.frame(height: bottomPadding)
                .plainRow(insets: EdgeInsets())
                .accessibilityHidden(true)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
    }

    // MARK: Đầu trang

    private var header: some View {
        HStack(alignment: .center, spacing: NoizeSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.savedMixes.count) mix của bạn · \(model.scenes.count) gợi ý")
                    .noizeFont(.eyebrow)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("Đã lưu")
                    .noizeFont(.title1)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: NoizeSpacing.xs)
            saveButton
        }
        .padding(.top, NoizeSpacing.sm)
        .padding(.bottom, NoizeSpacing.xxs)
    }

    /// "Lưu mix": mờ khi mix trống hoặc đủ 100 mix, vẫn chạm được để hiện thông báo lý do (docs/01 R-F08-4, toast.emptyMixSave).
    private var saveButton: some View {
        let reason = saveBlockedReason
        return Button {
            if let reason {
                NoizeHaptics.warning()
                model.toast = reason
            } else {
                NoizeHaptics.tap()
                sheetMode = .new
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                Text("Lưu mix").noizeFont(.callout)
            }
            .foregroundStyle(NoizeColor.accent)
            .padding(.horizontal, 14)
            .frame(minHeight: NoizeSize.hitTarget)
            .overlay(Capsule().strokeBorder(NoizeColor.accent, lineWidth: 1.5).frame(height: 36))
            .opacity(reason == nil ? 1 : 0.45)
            .contentShape(Capsule())
        }
        .buttonStyle(NoizePressStyle())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Lưu mix")
        .accessibilityHint(reason ?? "Lưu mix đang nghe")
    }

    private var saveBlockedReason: String? {
        if model.mix.layers.isEmpty { return "Mix đang trống, chưa có gì để lưu." }
        if model.savedMixes.count >= SavedText.maxSaved { return "Đã đủ 100 mix. Xóa bớt để lưu mix mới." }
        return nil
    }

    private func goToTab(_ tab: AppTab) {
        withAnimation(NoizeMotion.standard) { tabRaw = tab.rawValue }
    }
}

private extension View {
    /// Hàng List không nền, không đường kẻ, lề tùy chọn.
    func plainRow(insets: EdgeInsets) -> some View {
        self
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(insets)
    }
}

struct SavedView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SavedView().environmentObject(PreviewData.model(.savedMixes))
            SavedView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
        }
    }
}
