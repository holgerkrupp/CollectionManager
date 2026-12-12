import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("global.defaultCollectionIcon") private var defaultIcon = "square.stack.3d.up.fill"
    @AppStorage("global.confirmDeletes") private var confirmDeletes = true
    @AppStorage("onboarding.hasCompleted", store: ApplicationPreferences.defaults) private var onboardingCompleted = false
    @AppStorage(AppTips.resetRequestKey) private var tipsResetRequested = false
    @State private var gamesEANAPIKey = ""
    @State private var credentialMessage: String?
    @State private var showingLegacyReview = false
    @State private var showingDeduplicationConfirmation = false
    @State private var showingOnboarding = false
    @State private var deduplicationMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Defaults") {
                    TextField("Default collection icon", text: $defaultIcon)
                    CollectionSymbolPicker(selection: $defaultIcon, suggestedSymbolName: defaultIcon)
                    Toggle("Confirm before deleting", isOn: $confirmDeletes)
                }

                Section("Startup") {
                    Picker("When CollectionManager opens", selection: Binding(
                        get: { NavigationPreferences.startupBehavior },
                        set: { NavigationPreferences.startupBehavior = $0 }
                    )) {
                        Text("Continue Where I Left Off").tag(StartupNavigationBehavior.continueWhereLeftOff)
                        Text("Collection Overview").tag(StartupNavigationBehavior.overview)
                    }
                    Text("This preference is stored on this device and is not shared through iCloud.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Games EAN lookup") {
                    SecureField("API key", text: $gamesEANAPIKey)
                    Button("Save API key") {
                        do {
                            try GamesEANAPIKeyStore.save(gamesEANAPIKey)
                            gamesEANAPIKey = ""
                            credentialMessage = String(localized: "API key saved in Keychain.")
                        } catch { credentialMessage = error.localizedDescription }
                    }
                    .disabled(gamesEANAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Remove API key", role: .destructive) {
                        do {
                            try GamesEANAPIKeyStore.save("")
                            gamesEANAPIKey = ""
                            credentialMessage = String(localized: "API key removed. Game lookup requires your own key.")
                        } catch { credentialMessage = error.localizedDescription }
                    }
                    if let credentialMessage { Text(credentialMessage).font(.footnote) }
                    Text("Games EAN lookup requires your own API key. Save it in this device’s Keychain; no built-in key is supplied. The barcode, authentication header and normal network request metadata are sent to levelcomplete.de. You can add games manually without a key.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Account") {
                    Label("iCloud status", systemImage: "icloud")
                    Text("Cloud sharing uses your private CloudKit database and shared database.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if store.legacyReviewCount > 0 {
                    Section("Recovered changes") {
                        Text("Some older local records could not be matched to iCloud. They remain on this device and have not been uploaded automatically.")
                        Button("Review recovered changes") { showingLegacyReview = true }
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.shortVersion)
                    LabeledContent("Build", value: Bundle.main.buildNumber)
                    Link(destination: URL(string: "https://github.com/holgerkrupp/CollectionManager/issues/new")!) {
                        Label("Support and troubleshooting", systemImage: "questionmark.circle")
                    }
                    Link(destination: URL(string: "https://github.com/holgerkrupp/CollectionManager/blob/main/README.md#privacy-and-security")!) {
                        Label("Privacy information", systemImage: "hand.raised")
                    }
                }

                Section("Help") {
                    Button {
                        showingOnboarding = true
                    } label: {
                        Label("Show Onboarding", systemImage: "questionmark.circle")
                    }
                    Button {
                        tipsResetRequested = true
                    } label: {
                        Label("Show Tips Again", systemImage: "lightbulb")
                    }
                    .disabled(tipsResetRequested)
                    if tipsResetRequested {
                        Text("Tips will appear again the next time you open the app.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("Remove duplicate items", role: .destructive) {
                        showingDeduplicationConfirmation = true
                    }
                    .disabled(store.selectedCollection?.role.canEdit != true)
                    if let deduplicationMessage {
                        Text(deduplicationMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Collection maintenance")
                } footer: {
                    if let collection = store.selectedCollection {
                        Text("Checks \(collection.name) for items with the same title, brand, and variant regardless of capitalization. The newest copy is kept.")
                    } else {
                        Text("Select a collection before removing duplicates.")
                    }
                }
            }
            .sheet(isPresented: $showingLegacyReview) { LegacyReconciliationView().environment(store) }
            .navigationTitle("Settings")
            .platformFullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView {
                    onboardingCompleted = true
                    showingOnboarding = false
                }
            }
            .confirmationDialog("Remove duplicate items? The newest copy will be kept.", isPresented: $showingDeduplicationConfirmation, titleVisibility: .visible) {
                Button("Remove Duplicates", role: .destructive) {
                    guard let removed = store.deduplicateItems() else { deduplicationMessage = nil; return }
                    deduplicationMessage = removed == 0 ? String(localized: "No duplicates found.") : String(localized: "Duplicate items removed: \(removed)")
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

private extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? String(localized: "Development") }
    var buildNumber: String { object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
}

struct CollectionSettingsView: View {
    @Environment(AppStore.self) private var store; @Environment(\.dismiss) private var dismiss; let collection: CollectionModel
    @State private var statuses: [CollectionStatus]
    @State private var metadataFields: [MetadataFieldDefinition]
    @State private var defaultState: ItemState
    @State private var barcodeRequired = false
    @AppStorage private var notifySharedItemAdded: Bool
    @AppStorage private var notifySharedItemRemoved: Bool
    @AppStorage private var notifyAutomaticSyncItemAdded: Bool
    @AppStorage private var notifyAutomaticSyncStatusChanged: Bool

    init(collection: CollectionModel) {
        self.collection = collection
        let configured = collection.statuses.isEmpty ? CollectionStatus.defaults : collection.statuses
        _statuses = State(initialValue: configured)
        _metadataFields = State(initialValue: collection.metadataFields)
        _defaultState = State(initialValue: configured.first(where: { $0.id == collection.defaultStatusID }).map { ItemState(rawValue: $0.id) } ?? configured.first.map { ItemState(rawValue: $0.id) } ?? .wanted)
        _barcodeRequired = State(initialValue: collection.barcodeRequired)
        _notifySharedItemAdded = AppStorage(wrappedValue: false, LocalNotificationPreferences.key(.sharedItemAdded, collectionID: collection.id))
        _notifySharedItemRemoved = AppStorage(wrappedValue: false, LocalNotificationPreferences.key(.sharedItemRemoved, collectionID: collection.id))
        _notifyAutomaticSyncItemAdded = AppStorage(wrappedValue: false, LocalNotificationPreferences.key(.automaticSyncItemAdded, collectionID: collection.id))
        _notifyAutomaticSyncStatusChanged = AppStorage(wrappedValue: false, LocalNotificationPreferences.key(.automaticSyncStatusChanged, collectionID: collection.id))
    }

    var body: some View {
        Form {
            Section {
                ForEach($statuses) { $status in
                    NavigationLink {
                        StatusEditorView(status: $status)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: status.symbol).foregroundStyle(status.color.color)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(status.name.isEmpty ? String(localized: "Unnamed status") : status.name)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    guard statuses.count - offsets.count >= 1 else { return }
                    statuses.remove(atOffsets: offsets)
                }
                .onMove { statuses.move(fromOffsets: $0, toOffset: $1) }

                Button { statuses.append(CollectionStatus(name: String(localized: "New status"), color: .indigo, symbol: "circle")) } label: {
                    Label("Add status", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Statuses")
            } footer: {
                Text("Tap a status to edit it. Use Edit to reorder or remove statuses. Removing one moves its existing items to the first remaining status.")
            }

            Section {
                ForEach($metadataFields) { $field in
                    NavigationLink {
                        MetadataFieldDefinitionEditorView(field: $field)
                    } label: {
                        HStack {
                            Label(field.name.isEmpty ? String(localized: "Unnamed field") : field.name, systemImage: field.type.symbol)
                            Spacer()
                            if field.showsInItemRows {
                                Image(systemName: "eye.fill")
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Shown in item rows")
                            }
                        }
                    }
                }
                .onDelete { metadataFields.remove(atOffsets: $0) }
                .onMove { metadataFields.move(fromOffsets: $0, toOffset: $1) }

                Button {
                    metadataFields.append(MetadataFieldDefinition())
                } label: {
                    Label("Add metadata field", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Item metadata")
            } footer: {
                Text("Tap a field to edit it. Use Edit to reorder or remove fields. Custom fields appear when adding or editing every item in this collection. Removing one hides its existing values but does not delete them.")
            }

            Section("Adding") {
                Picker("Default status", selection: $defaultState) {
                    ForEach(statuses) { status in
                        Text(status.name).tag(ItemState(rawValue: status.id))
                    }
                }
                Toggle("Require barcode", isOn: $barcodeRequired)
            }

            Section {
                Toggle("Another user added an item", isOn: $notifySharedItemAdded)
                    .onChange(of: notifySharedItemAdded) { _, enabled in LocalNotificationService.shared.userEnabledNotification(enabled) }
                Toggle("Another user removed an item", isOn: $notifySharedItemRemoved)
                    .onChange(of: notifySharedItemRemoved) { _, enabled in LocalNotificationService.shared.userEnabledNotification(enabled) }
                Toggle("Automatic sync added an item", isOn: $notifyAutomaticSyncItemAdded)
                    .onChange(of: notifyAutomaticSyncItemAdded) { _, enabled in LocalNotificationService.shared.userEnabledNotification(enabled) }
                Toggle("Automatic sync changed a matched item's status", isOn: $notifyAutomaticSyncStatusChanged)
                    .onChange(of: notifyAutomaticSyncStatusChanged) { _, enabled in LocalNotificationService.shared.userEnabledNotification(enabled) }
            } header: {
                Text("Notifications")
            } footer: {
                Text("These preferences are stored only on this device and are never included in iCloud sync.")
            }
        }
        .navigationTitle("Collection settings")
        .disabled(!collection.role.canEdit)
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .platformLeading) {
                EditButton()
            }
            #endif
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { save() }
            }
        }
    }

    private func save() {
        var updated = collection
        var cleaned = statuses
        for index in cleaned.indices {
            cleaned[index].name = cleaned[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned[index].name.isEmpty { cleaned[index].name = String(localized: "Status \(index + 1)") }
            if cleaned[index].symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { cleaned[index].symbol = "circle" }
        }
        updated.statuses = cleaned
        updated.defaultStatusID = cleaned.contains(where: { $0.id == defaultState.rawValue }) ? defaultState.rawValue : (cleaned.first?.id ?? ItemState.wanted.rawValue)
        updated.barcodeRequired = barcodeRequired
        updated.metadataFields = metadataFields.enumerated().map { index, field in
            var field = field
            field.name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if field.name.isEmpty { field.name = String(localized: "Field \(index + 1)") }
            return field
        }
        if store.updateCollection(updated) { dismiss() }
    }
}

struct MetadataFieldDefinitionEditorView: View {
    @Binding var field: MetadataFieldDefinition

    var body: some View {
        Form {
            Section("Field") {
                TextField("Name", text: $field.name)
                Picker("Type", selection: $field.type) {
                    ForEach(MetadataFieldType.allCases) { type in
                        Label(type.label, systemImage: type.symbol).tag(type)
                    }
                }
                Toggle("Show in item rows", isOn: $field.showsInItemRows)
            }
            Section {
                Label(field.name.isEmpty ? String(localized: "Field name") : field.name, systemImage: field.type.symbol)
            } header: {
                Text("Preview")
            } footer: {
                Text("Changing a field's type keeps existing values. Each item can replace its value the next time it is edited.")
            }
        }
        .navigationTitle("Edit metadata field")
    }
}

struct StatusEditorView: View {
    @Binding var status: CollectionStatus

    var body: some View {
        Form {
            Section("Status") {
                TextField("Name", text: $status.name)
                Picker("Color", selection: $status.color) {
                    ForEach(StatusColor.allCases) { color in
                        Label(color.rawValue.capitalized, systemImage: "circle.fill").foregroundStyle(color.color).tag(color)
                    }
                }
                TextField("SF Symbol", text: $status.symbol)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                CollectionSymbolPicker(selection: $status.symbol, suggestedSymbolName: status.symbol, tint: status.color.color)
            }
            Section("Preview") {
                Label(status.name.isEmpty ? String(localized: "Status") : status.name, systemImage: status.symbol.isEmpty ? "circle" : status.symbol)
                    .foregroundStyle(status.color.color)
            }
        }
        .navigationTitle("Edit status")
    }
}

struct EditCollectionView: View {
    @Environment(AppStore.self) private var store; @Environment(\.dismiss) private var dismiss; let original: CollectionModel
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var name: String; @State private var subtitle: String; @State private var icon: String; @State private var category: CollectionCategory
    init(collection: CollectionModel) { original = collection; _name = State(initialValue: collection.name); _subtitle = State(initialValue: collection.subtitle); _icon = State(initialValue: collection.icon); _category = State(initialValue: collection.category) }
    var body: some View { NavigationStack { Form { TextField("Name", text: $name); categoryPicker; TextField("Sharing label", text: $subtitle); TextField("SF Symbol", text: $icon); CollectionSymbolPicker(selection: $icon, suggestedSymbolName: icon); Section { Text("Category controls barcode providers and item detail fields.").font(.footnote).foregroundStyle(.secondary); customizeStatusesAndMetadata } }.navigationTitle("Edit collection").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { var collection = store.selectedCollection?.id == original.id ? store.selectedCollection! : original; collection.name = name; collection.subtitle = subtitle; collection.icon = icon; collection.category = category; if store.updateCollection(collection) { dismiss() } } } } } }

    /// macOS opens the resizable settings window instead of pushing a form into
    /// this sheet. The sheet is deliberately left open so pending name or icon
    /// edits are not discarded.
    @ViewBuilder private var customizeStatusesAndMetadata: some View {
        #if os(macOS)
        Button("Customize Statuses and Metadata…") { openWindow(id: CollectionSettingsWindow.id, value: original.id) }
        #else
        NavigationLink("Customize statuses and metadata") { CollectionSettingsView(collection: store.selectedCollection ?? original) }
        #endif
    }

    @ViewBuilder private var categoryPicker: some View {
        Picker("Category", selection: $category) {
            ForEach(["Consumables & Care", "Games & Play", "Books & Media", "Toys, Collectibles & General Products", "Flexible"], id: \.self) { group in
                Section { ForEach(CollectionCategory.allCases.filter { $0.pickerGroup == group }) { Text($0.name).tag($0) } } header: { Text(LocalizedStringKey(group)) }
            }
        }
    }
}

struct NewCollectionView: View {
    @Environment(AppStore.self) private var store; @Environment(\.dismiss) private var dismiss
    @State private var name = ""; @State private var subtitle = String(localized: "Private"); @State private var icon = "square.stack.3d.up.fill"; @State private var category: CollectionCategory = .custom
    var body: some View { NavigationStack { Form { TextField("Collection name", text: $name); categoryPicker; TextField("Sharing", text: $subtitle); TextField("SF Symbol", text: $icon); CollectionSymbolPicker(selection: $icon, suggestedSymbolName: icon); Text("Category controls barcode providers and item detail fields.").font(.footnote).foregroundStyle(.secondary) }.navigationTitle("New collection").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Create") { if store.addCollection(name: name, icon: icon, subtitle: subtitle, category: category) { dismiss() } }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) } } } }
    @ViewBuilder private var categoryPicker: some View {
        Picker("Category", selection: $category) {
            ForEach(["Consumables & Care", "Games & Play", "Books & Media", "Toys, Collectibles & General Products", "Flexible"], id: \.self) { group in
                Section { ForEach(CollectionCategory.allCases.filter { $0.pickerGroup == group }) { Text($0.name).tag($0) } } header: { Text(LocalizedStringKey(group)) }
            }
        }
    }
}
