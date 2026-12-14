// Tab Âm thanh (docs/02 mục 6.2): 87 âm theo 10 nhóm + "Của bạn", tìm kiếm không phân biệt dấu,
// nghe thử, khay trộn 8 lớp ở đáy. Chỉ đọc và gọi AppModel; không chạm engine.

import SwiftUI
import UniformTypeIdentifiers
import NoizeCore

/// Bộ lọc của hàng chip. Lưu ở `@SceneStorage("ui.libraryFilter")` dạng "all", "imported" hoặc "cat:<id>".
private enum LibraryFilter: Hashable {
    case all
    case category(String)
    case imported

    init(raw: String) {
        if raw == "imported" { self = .imported }
        else if raw.hasPrefix("cat:") { self = .category(String(raw.dropFirst(4))) }
        else { self = .all }
    }

    var raw: String {
        switch self {
        case .all: return "all"
        case .imported: return "imported"
        case .category(let id): return "cat:\(id)"
        }
    }
}

/// Sheet đang mở từ tab Âm thanh; mỗi lúc chỉ một sheet (docs/02 mục 5).
private enum LibrarySheet: Identifiable {
    case detail(soundID: String, startsPreviewing: Bool)
    case layer(UUID)
    case save

    var id: String {
        switch self {
        case .detail(let soundID, _): return "detail:\(soundID)"
        case .layer(let id): return "layer:\(id.uuidString)"
        case .save: return "save"
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Chỗ thanh tab nổi chiếm, do RootView đặt (TabBarMetrics); 0 khi bàn phím mở.
    @Environment(\.tabContentInset) private var tabInset
    @SceneStorage("ui.libraryFilter") private var filterRaw = "all"

    @State private var searchText = ""
    @State private var activeSheet: LibrarySheet?
    @State private var isTrayExpanded = false
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var hint: SoundHint?
    @State private var pendingHint: SoundHint?
    @State private var actionsTarget: ImportedSound?
    @State private var renameTarget: ImportedSound?
    @State private var renameText = ""
    @State private var deleteTarget: ImportedSound?
    @State private var metrics = ContainerMetrics()
    @FocusState private var isSearchFocused: Bool

    private static let maxImported = 50

    private var filter: LibraryFilter {
        let parsed = LibraryFilter(raw: filterRaw)
        if case .category(let id) = parsed, model.catalog.category(id) == nil { return .all }
        return parsed
    }

    private var filterBinding: Binding<LibraryFilter> {
        Binding(get: { filter }, set: { filterRaw = $0.raw })
    }

    private var filterItems: [LibraryFilter] {
        [.all] + model.catalog.categories.map { .category($0.id) } + [.imported]
    }

    private var query: String { LibrarySearch.normalizedQuery(searchText) }
    private var isSearching: Bool { !query.isEmpty }
    private var columnCount: Int { dynamicTypeSize >= .accessibility1 ? 2 : 3 }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: NoizeSpacing.gutter), count: columnCount)
    }

    private var soundCount: Int { model.catalog.sounds.count + model.importedSounds.count }
    private var importedSorted: [ImportedSound] { model.importedSounds.sorted { $0.addedAt > $1.addedAt } }

    private var maxTrayHeight: CGFloat { metrics.screenHeight * 0.6 }
    /// Khay trộn ẩn khi mix trống hoặc khi đang gõ tìm kiếm (bàn phím che mất chỗ).
    private var showsTray: Bool { !model.mix.layers.isEmpty && !isSearchFocused }

    /// Chỗ thêm dưới danh sách cho khay trộn (thu gọn hoặc đang mở); chỗ thanh tab do `noizeTabBottomInset()` lo.
    private var trayExtraPadding: CGFloat {
        guard showsTray else { return 0 }
        return MixerTray.height(layerCount: model.mix.layers.count, isExpanded: isTrayExpanded,
                                maxExpandedHeight: maxTrayHeight) + TabBarMetrics.breathing
    }

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                header
                searchField
                chipRow
                scrollContent
            }
        }
        .trackContainerMetrics($metrics)
        .overlay(alignment: .bottom) {
            // Khay trộn nằm trên thanh tab nổi: cách đáy vùng an toàn đúng `tabContentInset` (thanh tab + 12).
            VStack(spacing: 0) {
                if showsTray {
                    MixerTray(isExpanded: $isTrayExpanded,
                              maxExpandedHeight: maxTrayHeight,
                              onOpenLayer: { activeSheet = .layer($0) },
                              onSave: openSaveSheet)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, tabInset)
            .frame(maxWidth: .infinity)
        }
        .noizeAnimation(NoizeMotion.panel, value: showsTray)
        .onChange(of: model.mix.layers.isEmpty) { if $0 { isTrayExpanded = false } }
        .onDisappear { model.stopPreview() }
        // QA-001: mở sheet thì bỏ tiêu điểm ô tìm, nếu không iOS trả tiêu điểm (và bàn phím) khi sheet/hộp "Lưu ý" đóng.
        .onChange(of: activeSheet != nil) { if $0 { isSearchFocused = false } }
        .onChange(of: hint != nil) { if $0 { isSearchFocused = false } }
        .sheet(item: $activeSheet, onDismiss: presentPendingHint) { sheet in
            sheetContent(sheet)
        }
        .background(Color.clear.soundHintAlert($hint))
        .background(Color.clear.fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio],
                                             allowsMultipleSelection: false, onCompletion: handleImport))
        .background(Color.clear.alert("Đổi tên", isPresented: Binding(get: { renameTarget != nil },
                                                                     set: { if !$0 { renameTarget = nil } }),
                                      presenting: renameTarget) { target in
            TextField("Tên âm", text: $renameText)
            Button("Xong") { commitRename(target) }
            Button("Hủy", role: .cancel) {}
        })
        .background(Color.clear.confirmationDialog(actionsTarget?.name ?? "", isPresented: Binding(get: { actionsTarget != nil },
                                                                                              set: { if !$0 { actionsTarget = nil } }),
                                                   titleVisibility: .visible, presenting: actionsTarget) { target in
            Button("Nghe thử") { model.preview(soundID: LayerState.importedSoundID(target.id)) }
            Button("Đổi tên") { beginRename(target) }
            Button("Xóa", role: .destructive) { beginDelete(target) }
            Button("Hủy", role: .cancel) {}
        })
        .background(Color.clear.confirmationDialog("Xóa “\(deleteTarget?.name ?? "")” khỏi máy?",
                                                   isPresented: Binding(get: { deleteTarget != nil },
                                                                        set: { if !$0 { deleteTarget = nil } }),
                                                   titleVisibility: .visible, presenting: deleteTarget) { target in
            Button("Xóa", role: .destructive) { model.deleteImported(id: target.id) }
            Button("Hủy", role: .cancel) {}
        } message: { _ in
            Text("Âm này cũng bị bỏ khỏi mix. Mix đã lưu có âm này sẽ bị thiếu âm.")
        })
    }

    // MARK: Đầu trang, tìm kiếm, chip

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(soundCount) âm · trộn tối đa \(MixState.maxLayers) lớp")
                    .noizeFont(.eyebrow).foregroundStyle(NoizeColor.textSecondary)
                Text("Âm thanh").noizeFont(.title1).foregroundStyle(NoizeColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            mixPill
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.top, NoizeSpacing.sm)
    }

    private var mixPill: some View {
        let count = model.mix.layers.count
        let color = count >= MixState.maxLayers ? NoizeColor.warning : NoizeColor.playing
        return Button {
            guard count > 0 else { return }
            NoizeHaptics.tap()
            withAnimation(NoizeMotion.panel) { isTrayExpanded = true }
        } label: {
            Text("Trộn \(count)/\(MixState.maxLayers)")
                .noizeFont(.callout).monospacedDigit()
                .foregroundStyle(color)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(color.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).strokeBorder(color.opacity(0.25), lineWidth: 1))
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Trộn \(count) trên \(MixState.maxLayers) lớp")
        .accessibilityHint(count > 0 ? "Chạm hai lần để mở khay trộn" : "")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15)).foregroundStyle(NoizeColor.textSecondary)
                .accessibilityHidden(true)
            TextField("", text: $searchText,
                      prompt: Text("Tìm âm, ví dụ: mưa, quạt, chuông").foregroundColor(NoizeColor.textTertiary))
                .noizeFont(.body)
                .foregroundStyle(NoizeColor.textPrimary)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isSearchFocused)
                .accessibilityLabel("Tìm âm")
                .accessibilityIdentifier("library.search")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16)).foregroundStyle(NoizeColor.textSecondary)
                        .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xóa chữ tìm")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, searchText.isEmpty ? 12 : 0)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(NoizeColor.surface))
        .overlay(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).strokeBorder(NoizeColor.border, lineWidth: 1))
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.top, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var chipRow: some View {
        FilterChipRow(items: filterItems, selection: filterBinding) { item in
            switch item {
            case .all: return "Tất cả"
            case .imported: return LibrarySearch.importedGroupName
            case .category(let id): return model.catalog.category(id)?.name ?? id
            }
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.top, 4)
    }

    // MARK: Nội dung cuộn

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isSearching {
                    searchResults
                } else {
                    switch filter {
                    case .all:
                        ForEach(model.catalog.categories) { category in
                            categorySection(category)
                        }
                        importedSection(showsHeader: true)
                    case .category(let id):
                        if let category = model.catalog.category(id) {
                            soundGrid(sounds(in: category))
                                .padding(.top, NoizeSpacing.xs)
                        }
                    case .imported:
                        importedSection(showsHeader: false)
                            .padding(.top, NoizeSpacing.xs)
                    }
                }
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.bottom, trayExtraPadding)
            .noizeTabBottomInset()
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func sounds(in category: SoundCategory) -> [SoundDefinition] {
        model.catalog.sounds.filter { $0.category == category.id }
    }

    @ViewBuilder
    private func categorySection(_ category: SoundCategory) -> some View {
        let items = sounds(in: category)
        if !items.isEmpty {
            SectionHeader(category.name)
            soundGrid(items)
        }
    }

    private func soundGrid(_ items: [SoundDefinition]) -> some View {
        LazyVGrid(columns: columns, spacing: NoizeSpacing.gutter) {
            ForEach(items) { sound in
                LibrarySoundTile(sound: sound,
                                 onDetail: { activeSheet = .detail(soundID: sound.id, startsPreviewing: true) },
                                 onHint: { hint = $0 })
            }
        }
    }

    private func importedSection(showsHeader: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsHeader { SectionHeader(LibrarySearch.importedGroupName) }
            LazyVGrid(columns: columns, spacing: NoizeSpacing.gutter) {
                importTile
                ForEach(importedSorted) { sound in
                    LibraryImportedTile(sound: sound, onActions: { actionsTarget = sound })
                }
            }
        }
    }

    private var importTile: some View {
        let isFull = model.importedSounds.count >= Self.maxImported
        return SoundTile.importButton(isBusy: isImporting) {
            if isFull {
                NoizeHaptics.warning()
                model.toast = "Đã đủ \(Self.maxImported) âm của bạn. Xóa bớt để nhập thêm."
            } else {
                showImporter = true
            }
        }
        .opacity(isFull ? 0.45 : 1)
    }

    @ViewBuilder
    private var searchResults: some View {
        let found = LibrarySearch.results(query: searchText, sounds: model.catalog.sounds, categories: model.catalog.categories)
        let foundImported = LibrarySearch.importedResults(query: searchText, imported: importedSorted)
        let total = found.count + foundImported.count
        if total == 0 {
            Text("Không có âm nào khớp “\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))”.")
                .noizeFont(.body).foregroundStyle(NoizeColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, NoizeSpacing.xxxl)
        } else {
            Text("\(total) kết quả")
                .noizeFont(.sectionLabel).foregroundStyle(NoizeColor.textSecondary)
                .padding(.top, NoizeSpacing.lg).padding(.bottom, NoizeSpacing.gutter)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: NoizeSpacing.gutter) {
                ForEach(found) { sound in
                    LibrarySoundTile(sound: sound,
                                     onDetail: { activeSheet = .detail(soundID: sound.id, startsPreviewing: true) },
                                     onHint: { hint = $0 })
                }
                ForEach(foundImported) { sound in
                    LibraryImportedTile(sound: sound, onActions: { actionsTarget = sound })
                }
            }
        }
    }

    // MARK: Sheet

    @ViewBuilder
    private func sheetContent(_ sheet: LibrarySheet) -> some View {
        switch sheet {
        case .detail(let soundID, let startsPreviewing):
            if let sound = model.catalog.sound(soundID) {
                SoundDetailSheet(sound: sound, startsPreviewing: startsPreviewing, onHint: { pendingHint = $0 })
            }
        case .layer(let id):
            LayerSheet(layerID: id)
        case .save:
            SaveMixSheet(mode: .new)
        }
    }

    /// "Lưu mix" của khay: đủ 100 mix thì chỉ báo lý do (R-F08-4), còn lại mở `SaveMixSheet` lưu mới.
    private func openSaveSheet() {
        if model.savedMixes.count >= SavedText.maxSaved {
            NoizeHaptics.warning()
            model.toast = AppText.maxSaved
        } else {
            activeSheet = .save
        }
    }

    /// Lời nhắc sinh ra khi thêm âm trong sheet: chờ sheet đóng rồi mới hiện.
    private func presentPendingHint() {
        model.stopPreview()
        guard let pending = pendingHint else { return }
        pendingHint = nil
        hint = pending
    }

    // MARK: Nhập, đổi tên, xóa âm của bạn

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        isImporting = true
        Task { @MainActor in
            await model.importSound(from: url)
            isImporting = false
        }
    }

    private func beginRename(_ target: ImportedSound) {
        renameText = target.name
        // Chờ hộp thoại hành động đóng hẳn rồi mới mở hộp đổi tên.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { renameTarget = target }
    }

    private func commitRename(_ target: ImportedSound) {
        let trimmed = String(renameText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty else { return }
        model.renameImported(id: target.id, name: trimmed)
    }

    private func beginDelete(_ target: ImportedSound) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { deleteTarget = target }
    }
}

struct LibraryView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LibraryView().environmentObject(PreviewData.model(.threeLayersSleep))
            LibraryView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
            LibraryView().environmentObject(PreviewData.model(.eightLayers))
        }
    }
}
