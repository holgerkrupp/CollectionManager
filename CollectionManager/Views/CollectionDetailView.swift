import SwiftUI
import UniformTypeIdentifiers

import AppIntents
import TipKit

struct CollectionDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @AppStorage("collection.layout.usesTable", store: ApplicationPreferences.defaults) private var prefersTableLayout = false
    @State private var showingAddItem = false; @State private var showingBulkEdit = false; @State private var showingTagManager = false; @State private var showingDeleteAllConfirmation = false
    @State private var showingImporter = false; @State private var showingWebSync = false; @State private var showingEditCollection = false; @State private var showingSharing = false; @State private var csvImportFile: CSVImportRoute?; @State private var csvImportError: String?; @State private var isImporting = false
    @State private var showingSyncError = false
    @State private var importCollectionID: UUID?
    @State private var htmlImportTarget: HTMLImportRoute?
    private struct CSVImportRoute: Identifiable {
        let file: CSVParsedFile
        let collectionID: UUID
        var id: UUID { file.id }
    }
    private struct HTMLImportRoute: Identifiable {
        let collectionID: UUID
        var id: UUID { collectionID }
    }
    private let tableLayoutTip = TableLayoutTip()
    private let bulkEditTip = BulkEditTip()
    private let shareTip = ShareCollectionTip()
    var body: some View {
        @Bindable var store = store
        // Register the file picker's immutable target in this presentation's
        // body too; a first presentation must not capture an older State value.
        let filePickerCollectionID = importCollectionID
        Group { if showsTableLayout { tableLayout } else { cardLayout } }
            .refreshable { await store.syncCollections() }
            .background(Color.platformGroupedBackground).navigationTitle(store.selectedCollection?.name ?? "Collection")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $store.searchText, prompt: "Search items, metadata, tags…")
            .onSubmit(of: .search) { AppTips.listFiltered.sendDonation() }
            .task(id: store.items.count) { TableLayoutTip.itemCount = store.items.count }
            .onChange(of: prefersTableLayout, initial: true) { _, usesTable in if usesTable { tableLayoutTip.invalidate(reason: .actionPerformed) } }
            .toolbar { ToolbarItemGroup(placement: .platformTrailing) { if supportsTableLayout { layoutPicker }; moreMenu; Button { showingAddItem = true } label: { Label("Add item", systemImage: "plus") }.buttonStyle(.borderedProminent).help("Add a new item to this collection").disabled(store.selectedCollection?.role.canEdit != true) } }
            .sheet(isPresented: $showingAddItem) { AddItemView() }
            .sheet(item: $store.openedItem) { EditItemView(item: $0) }
            .appEntityIdentifier(store.selectedCollection.map { EntityIdentifier(for: CollectionEntity.self, identifier: $0.id) })
            .sheet(isPresented: $showingBulkEdit) { BulkEditItemsView(items: store.visibleItems) }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.commaSeparatedText, .text], allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                guard let collectionID = filePickerCollectionID else { return }
                isImporting = true
                Task {
                    let parsed = await Task.detached(priority: .userInitiated) {
                        guard url.startAccessingSecurityScopedResource() else { return (file: CSVParsedFile?.none, error: String?.some("The selected file could not be accessed.")) }
                        defer { url.stopAccessingSecurityScopedResource() }
                        do {
                            let file = try CollectionImporter().parseFile(Data(contentsOf: url), fileName: url.lastPathComponent)
                            guard !CollectionImporter().rows(in: file.text, delimiter: file.detectedDelimiter).isEmpty else {
                                return (file: CSVParsedFile?.none, error: String?.some("The CSV file does not contain any rows."))
                            }
                            return (file: CSVParsedFile?.some(file), error: String?.none)
                        } catch {
                            return (file: CSVParsedFile?.none, error: String?.some(error.localizedDescription))
                        }
                    }.value
                    isImporting = false
                    csvImportFile = parsed.file.map { CSVImportRoute(file: $0, collectionID: collectionID) }
                    csvImportError = parsed.error
                }
            }
            .sheet(item: $csvImportFile) { route in CSVImportView(file: route.file, collectionID: route.collectionID) }
            .sheet(item: $htmlImportTarget) { route in HTMLImportView(collectionID: route.collectionID) }
            .sheet(isPresented: $showingWebSync) { WebSyncListView() }
            .sheet(isPresented: $showingTagManager) { if let collection = store.selectedCollection { TagManagementView(collection: collection) } }
            #if os(iOS)
            .sheet(isPresented: $showingEditCollection) { if let collection = store.selectedCollection { EditCollectionView(collection: collection) } }
            #endif
            .sheet(isPresented: $showingSharing) { if let collection = store.selectedCollection { CloudSharingView(collection: collection) } }
            .confirmationDialog("Delete all items in this collection? This cannot be undone.", isPresented: $showingDeleteAllConfirmation, titleVisibility: .visible) {
                Button("Delete All Items", role: .destructive) { Task { _ = await store.deleteAllItems() } }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Delete failed", isPresented: Binding(get: { store.itemActionError != nil }, set: { if !$0 { store.itemActionError = nil } })) {
                Button("OK") { store.itemActionError = nil }
            } message: {
                Text(store.itemActionError ?? "")
            }
            .alert("iCloud sync error", isPresented: $showingSyncError) {
                Button("Retry") { Task { await store.syncCollections() } }
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.syncError ?? "The sync error is no longer active.")
            }
            .alert("CSV import failed", isPresented: Binding(get: { csvImportError != nil }, set: { if !$0 { csvImportError = nil } })) {
                Button("OK") { csvImportError = nil }
            } message: {
                Text(csvImportError ?? "The file could not be read.")
            }
    }
    private func openCSVImporter() {
        guard let collectionID = store.selectedCollection?.id else { return }
        importCollectionID = collectionID
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing"), ProcessInfo.processInfo.environment["CM_TEST_CSV_FIXTURE"] == "basic" {
            do {
                let file = try CollectionImporter().parseFile(Data("Title,Brand,Quantity\r\nCSV fixture item,Example,2\r\n".utf8), fileName: "UI-fixture.csv")
                csvImportFile = CSVImportRoute(file: file, collectionID: collectionID)
            } catch { csvImportError = error.localizedDescription }
            return
        }
        #endif
        showingImporter = true
    }

    private func openHTMLImporter() {
        guard let collectionID = store.selectedCollection?.id else { return }
        htmlImportTarget = HTMLImportRoute(collectionID: collectionID)
    }

    private var moreMenu: some View {
        Menu {
            Group {
                Button { showingAddItem = true } label: { Label("Add item", systemImage: "plus") }
                Button { openCSVImporter() } label: { Label("Import CSV", systemImage: "square.and.arrow.down") }
                Button { openHTMLImporter() } label: { Label("Import web / HTML", systemImage: "globe") }
                Button { showingWebSync = true } label: { Label("Background web sync", systemImage: "arrow.triangle.2.circlepath") }
                Button { showingTagManager = true } label: { Label("Manage tags", systemImage: "tag") }
                Button(role: .destructive) { showingDeleteAllConfirmation = true } label: { Label("Delete all items", systemImage: "trash") }
                editCollectionMenuItem
            }
            .disabled(store.selectedCollection?.role.canEdit != true)
            Divider()
            Button(action: openSharing) { Label("Share collection", systemImage: "person.2") }
        } label: { Image(systemName: "ellipsis.circle") }
            .buttonStyle(.bordered)
            .accessibilityLabel("More")
            .help("Import, share, and manage this collection")
            // Sharing lives in this menu, so the tip points at it and offers
            // the action directly instead of explaining where to find it.
            .popoverTip(canShare ? shareTip : nil) { action in
                if action.id == ShareCollectionTip.shareActionID { openSharing() }
            }
    }

    private var canShare: Bool { store.selectedCollection?.role.canEdit == true }
    private var canBulkEdit: Bool { !store.visibleItems.isEmpty && store.selectedCollection?.role.canEdit == true }

    private func openSharing() {
        shareTip.invalidate(reason: .actionPerformed)
        showingSharing = true
    }

    /// macOS folds the name, icon, and category fields into the General pane of
    /// the settings window, so there is one entry point instead of a sheet that
    /// links onward to a second editor.
    @ViewBuilder private var editCollectionMenuItem: some View {
        #if os(macOS)
        if let collection = store.selectedCollection {
            Button { openWindow(id: CollectionSettingsWindow.id, value: collection.id) } label: { Label("Collection settings…", systemImage: "slider.horizontal.3") }
        }
        #else
        Button { showingEditCollection = true } label: { Label("Edit collection", systemImage: "pencil") }
        #endif
    }

    // The spreadsheet layout needs the full width of a regular size class to
    // be useful, so compact layouts (iPhone, slide over) keep the card list.
    private var supportsTableLayout: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }
    private var showsTableLayout: Bool { supportsTableLayout && prefersTableLayout }

    private var cardLayout: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) {syncBanner; pendingEditsBanner; stats; filterBar; progressBanners; LazyVStack(spacing: 12) { ForEach(store.visibleItems) { ItemCard(item: $0) } } }.padding(.horizontal).padding(.bottom, 24) }
    }

    private var tableLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            syncBanner
            // The filter bar scrolls horizontally, so it has to be pinned to
            // its intrinsic height or it competes with the table for space.
            filterBar.fixedSize(horizontal: false, vertical: true)
            progressBanners
            if let collection = store.selectedCollection {
                CollectionTableView(editSession: store.editSessions.session(for: collection.id))
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 16)
    }

    @ViewBuilder private var pendingEditsBanner: some View {
        if let collection = store.selectedCollection {
            let session = store.editSessions.session(for: collection.id)
            if session.hasChanges {
                HStack {
                    Label("Unsaved table edits", systemImage: "pencil.circle")
                    Spacer()
                    Button("Revert") { session.revert() }
                    Button("Save") {
                        if session.save(originals: store.items, canEdit: collection.role.canEdit, persist: {
                            store.updateItem($0, previousState: $1)
                        }) {
                            session.saveNewItem { title in
                                store.addItem(title: title, brand: "", variant: "", description: "",
                                              state: ItemState(rawValue: collection.defaultStatusID), quantity: 1, tags: []) != nil
                            }
                        }
                    }
                    .disabled(!collection.role.canEdit)
                }
                .font(.subheadline)
            }
        }
    }

    @ViewBuilder private var progressBanners: some View {
        if store.isBulkOperationInProgress { ProgressView("Deleting items…").frame(maxWidth: .infinity).padding() }
        if isImporting { ProgressView("Reading import…").frame(maxWidth: .infinity).padding() }
    }

    private var layoutPicker: some View {
        Picker("Layout", selection: $prefersTableLayout) {
            Label("Cards", systemImage: "square.grid.2x2").tag(false)
            Label("Table", systemImage: "tablecells").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 120)
        .help("Switch between the card list and the editable table")
        .popoverTip(tableLayoutTip)
    }

    private var header: some View { HStack { VStack(alignment: .leading, spacing: 4) { Text("Your shared shelf").font(.title2.bold()); Text("Everything you want to remember, together.").foregroundStyle(.secondary) }; Spacer(); Image(systemName: store.selectedCollection?.icon ?? "square.stack").font(.system(size: 32)).foregroundStyle(.pink).padding(14).background(.pink.opacity(0.12), in: .circle) } }
    private var syncBanner: some View { Group { if store.syncState == .syncing { Label("Syncing collaboration changes…", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary) } else if let error = store.syncError { HStack { Button { showingSyncError = true } label: { Label("Sync needs attention", systemImage: "exclamationmark.icloud") }.buttonStyle(.plain); Spacer(); Button("Retry") { Task { await store.syncCollections() } } }.font(.footnote).foregroundStyle(.orange).help(error) } else if store.syncState == .idle { Label("Changes are saved to iCloud", systemImage: "checkmark.icloud").font(.footnote).foregroundStyle(.secondary) } } }
    private var stats: some View { ScrollView(.horizontal) { HStack(spacing: 10) { ForEach(store.statusCounts, id: \.id) { status in StatTile(value: status.count, label: status.name, color: status.color.color, symbol: status.symbol).frame(minWidth: 112) } } }.scrollIndicators(.hidden) }
    private var filterBar: some View {
        @Bindable var store = store
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                FilterChip(title: String(localized: "All"), isSelected: store.selectedState == nil) { store.selectedState = nil }
                ForEach(store.statuses) { status in
                    let state = ItemState(rawValue: status.id)
                    FilterChip(title: status.name, icon: status.symbol, isSelected: store.selectedState == state) {
                        store.selectedState = store.selectedState == state ? nil : state
                        AppTips.listFiltered.sendDonation()
                    }
                    .tint(status.color.color)
                }
                Menu {
                    Button("All brands") { store.selectedBrand = nil }
                    ForEach(store.brands, id: \.self) { brand in
                        Button(brand) { store.selectedBrand = brand; AppTips.listFiltered.sendDonation() }
                    }
                } label: {
                    Label(store.selectedBrand ?? String(localized: "Brand"), systemImage: "line.3.horizontal.decrease.circle")
                }
                .buttonStyle(.bordered)
                .help("Show only items from one brand")
                Menu {
                    ForEach(ItemSort.builtInCases.filter { $0 == .updatedDescending || $0 == .titleAscending || store.hasDateTags }, id: \.self) { sort in
                        Button { store.itemSort = sort } label: {
                            if store.itemSort == sort {
                                Label(sort.label, systemImage: "checkmark")
                            } else {
                                Text(sort.label)
                            }
                        }
                    }
                    if let fields = store.selectedCollection?.metadataFields, !fields.isEmpty {
                        Divider()
                        ForEach(fields) { field in
                            Menu {
                                ForEach(SortDirection.allCases) { direction in
                                    let sort = ItemSort.metadata(fieldID: field.id, direction: direction)
                                    Button { store.itemSort = sort } label: {
                                        if store.itemSort == sort {
                                            Label(direction.label, systemImage: "checkmark")
                                        } else {
                                            Text(direction.label)
                                        }
                                    }
                                }
                            } label: {
                                Label(field.name, systemImage: field.type.symbol)
                            }
                        }
                    }
                } label: {
                    Label(store.itemSortLabel, systemImage: "arrow.up.arrow.down")
                }
                .buttonStyle(.bordered)
                .help("Choose how items are ordered")
                Button {
                    bulkEditTip.invalidate(reason: .actionPerformed)
                    showingBulkEdit = true
                } label: {
                    Label("Edit visible items (\(store.visibleItems.count))", systemImage: "square.and.pencil")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canBulkEdit)
                .help("Change the status of every item in the list")
                .popoverTip(canBulkEdit ? bulkEditTip : nil)
            }
        }
    }
}

struct StatTile: View { let value: Int; let label: String; let color: Color; var symbol: String? = nil; var body: some View { VStack(alignment: .leading, spacing: 5) { if let symbol { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true) }; Text("\(value)").font(.title.bold()).foregroundStyle(color); Text(label).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(.background, in: RoundedRectangle(cornerRadius: 16)).accessibilityElement(children: .combine).accessibilityLabel("\(label): \(value)") } }
struct FilterChip: View { let title: String; var icon: String?; let isSelected: Bool; let action: () -> Void; var body: some View { Button(action: action) { HStack(spacing: 5) { if let icon { Image(systemName: icon) }; Text(title) } }.buttonStyle(.bordered).tint(isSelected ? .accentColor : .secondary).background(isSelected ? Color.accentColor.opacity(0.1) : .clear, in: Capsule()) } }
