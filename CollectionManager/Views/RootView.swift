import SwiftUI
#if os(macOS)
import AppKit
#endif

struct RootView: View {
    @Environment(AppStore.self) private var store
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @AppStorage("onboarding.hasCompleted", store: ApplicationPreferences.defaults) private var onboardingCompleted = false
    @State private var showingNewCollection = false
    #if os(iOS)
    @State private var showingSettings = false
    #endif
    @State private var showingOnboarding = false
    @State private var collectionSearchText = ""
    @SceneStorage("navigation.destination") private var sceneDestinationRaw = NavigationDestination.overviewRawValue
    @State private var selectedDestination: NavigationDestination = .overview
    @State private var pendingNavigation: NavigationDestination?
    @State private var showingUnsavedEdits = false
    @State private var collectionPendingDeletion: CollectionModel?
    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { Optional(selectedDestination) }, set: requestSelection)) {
                Section {
                    Label("Overview", systemImage: "square.grid.2x2")
                        .tag(NavigationDestination.overview)
                }
                Section("Your collections") {
                    ForEach(filteredCollections) { collection in
                        CollectionRow(collection: collection)
                            .tag(NavigationDestination.collection(collection.id))
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if collection.role.canDelete {
                                    Button(role: .destructive) { collectionPendingDeletion = collection } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
                Section {
                    #if os(macOS)
                    Button {
                        NSApp.activate(ignoringOtherApps: true)
                        openSettings()
                    } label: { Label("Settings", systemImage: "gearshape") }
                    #else
                    Button { showingSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    #endif
                }
            }
                .listStyle(.sidebar)
                .searchable(text: $collectionSearchText, prompt: "Search collections")
                .refreshable { await store.syncCollections() }
                .navigationTitle("Collections")
                .onChange(of: store.navigationDestination) { _, destination in
                    selectedDestination = destination
                    sceneDestinationRaw = destination.rawValue
                }
                .toolbar { ToolbarItem(placement: .platformTrailing) { Button { showingNewCollection = true } label: { Label("New collection", systemImage: "plus") }.help("Create a new collection") } }
        } detail: {
            switch selectedDestination {
            case .overview:
                CollectionOverviewView { destination in
                    requestSelection(destination)
                }
            case .collection(let id):
                if store.selectedCollection?.id == id { CollectionDetailView() }
                else { ProgressView("Opening collection…") }
            }
        }
        .alert("Library update failed", isPresented: Binding(get: { store.persistenceError != nil }, set: { if !$0 { store.persistenceError = nil } })) {
            Button("OK") { store.persistenceError = nil }
        } message: { Text(store.persistenceError ?? String(localized: "Your library could not save this change.")) }
        .sheet(isPresented: $showingNewCollection) { NewCollectionView() }
        #if os(iOS)
        .sheet(isPresented: $showingSettings) { SettingsView() }
        #endif
        .platformFullScreenCover(isPresented: $showingOnboarding) {
            OnboardingView {
                onboardingCompleted = true
                showingOnboarding = false
            }
        }
        .onAppear {
            selectedDestination = store.navigationDestination
            sceneDestinationRaw = selectedDestination.rawValue
            AppTips.hasCompletedOnboarding = onboardingCompleted
            if !onboardingCompleted { showingOnboarding = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in store.refreshLocale() }
        .onChange(of: onboardingCompleted) { _, completed in AppTips.hasCompletedOnboarding = completed }
        .confirmationDialog("Save your table edits before leaving?", isPresented: $showingUnsavedEdits, titleVisibility: .visible) {
            Button("Save and Continue") {
                if saveCurrentEdits() { completeNavigation() }
            }
            Button("Discard and Continue", role: .destructive) {
                if let id = store.selectedCollection?.id { store.editSessions.session(for: id).revert() }
                completeNavigation()
            }
            Button("Keep Editing", role: .cancel) { pendingNavigation = nil }
        } message: {
            Text("Resizing and switching layouts keep your edits. Choose what happens when you leave this collection.")
        }

        .confirmationDialog("Delete this collection? All items and collection settings will be permanently deleted.", isPresented: Binding(get: { collectionPendingDeletion != nil }, set: { if !$0 { collectionPendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Delete Collection", role: .destructive) { if let collection = collectionPendingDeletion { Task { await store.deleteCollection(collection) } }; collectionPendingDeletion = nil }
        }
    }
    private func requestSelection(_ destination: NavigationDestination?) {
        let destination = destination ?? .overview
        guard destination != store.navigationDestination else {
            selectedDestination = destination
            return
        }
        if let currentID = store.selectedCollection?.id,
           store.editSessions.session(for: currentID).hasChanges {
            pendingNavigation = destination
            showingUnsavedEdits = true
        } else {
            commitNavigation(destination)
        }
    }

    private func completeNavigation() {
        guard let destination = pendingNavigation else { return }
        pendingNavigation = nil
        commitNavigation(destination)
    }

    private func commitNavigation(_ destination: NavigationDestination) {
        selectedDestination = destination
        sceneDestinationRaw = destination.rawValue
        store.select(destination)
    }

    private func saveCurrentEdits() -> Bool {
        guard let collection = store.selectedCollection else { return true }
        let session = store.editSessions.session(for: collection.id)
        guard session.save(originals: store.items, canEdit: collection.role.canEdit, persist: {
            store.updateItem($0, previousState: $1)
        }) else { return false }
        guard session.saveNewItem(create: { title in
            store.addItem(title: title, brand: "", variant: "", description: "",
                          state: ItemState(rawValue: collection.defaultStatusID), quantity: 1, tags: []) != nil
        }) else { return false }
        return !session.hasChanges
    }

    private var filteredCollections: [CollectionModel] {
        let query = collectionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.collections }
        return store.collections.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.caption.localizedCaseInsensitiveContains(query)
        }
    }

}

private struct CollectionOverviewView: View {
    @Environment(AppStore.self) private var store
    let onSelect: (NavigationDestination) -> Void

    private let cardColors: [Color] = [.indigo, .orange, .teal, .blue, .purple, .pink]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Your collection overview", systemImage: "square.grid.2x2")
                        .font(.title2.weight(.semibold))
                    Text(store.collections.isEmpty
                         ? String(localized: "Create a collection to start organizing the things you want to remember.")
                         : String(localized: "Choose a collection from the sidebar when you are ready to browse its items."))
                        .foregroundStyle(.secondary)
                }
                if !store.collections.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Collections")
                            .font(.headline)
                        LazyVStack(spacing: 12) {
                            ForEach(Array(store.collections.enumerated()), id: \.element.id) { index, collection in
                                Button {
                                    onSelect(.collection(collection.id))
                                } label: {
                                    CollectionOverviewCard(collection: collection, color: cardColors[index % cardColors.count])
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 24)
        }
        .background(Color.platformGroupedBackground.ignoresSafeArea())
        .navigationTitle("Overview")
    }
}

private struct CollectionOverviewCard: View {
    let collection: CollectionModel
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(collection.name)
                    .font(.title3.weight(.bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(collection.caption)
                    .font(.subheadline)
                    .lineLimit(2)
                    .opacity(0.88)
                Text(collection.category.name)
                    .font(.caption.weight(.medium))
                    .opacity(0.78)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: collection.icon)
                .font(.title2.weight(.semibold))
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(color.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: color.opacity(0.22), radius: 12, y: 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(collection.name), \(collection.caption), \(collection.category.name)")
        .accessibilityHint("Opens this collection")
    }
}

struct CollectionRow: View {
    let collection: CollectionModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: collection.icon)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 34, height: 34)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(collection.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(collection.name), \(collection.caption)")
    }
}
