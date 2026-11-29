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
                Section("Your collections") { ForEach(store.collections) { collection in CollectionRow(collection: collection).tag(NavigationDestination.collection(collection.id)).swipeActions(edge: .trailing, allowsFullSwipe: false) { if collection.role.canDelete { Button(role: .destructive) { collectionPendingDeletion = collection } label: { Label("Delete", systemImage: "trash") } } } } }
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
            }.refreshable { await store.syncCollections() }
                .navigationTitle("Collections")
                .onChange(of: store.navigationDestination) { _, destination in
                    selectedDestination = destination
                    sceneDestinationRaw = destination.rawValue
                }
                .toolbar { ToolbarItem(placement: .platformTrailing) { Button { showingNewCollection = true } label: { Label("New collection", systemImage: "plus") }.help("Create a new collection") } }
        } detail: {
            switch selectedDestination {
            case .overview:
                CollectionOverviewView()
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

}

private struct CollectionOverviewView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Your collection overview", systemImage: "square.grid.2x2")
                        .font(.title2.weight(.semibold))
                    Text(store.collections.isEmpty
                         ? String(localized: "Create a collection to start organizing the things you want to remember.")
                         : String(localized: "Choose a collection from the sidebar when you are ready to browse its items."))
                        .foregroundStyle(.secondary)
                }
                if !store.collections.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Collections").font(.headline)
                        ForEach(store.collections) { collection in
                            Label(collection.name, systemImage: collection.icon)
                                .foregroundStyle(.primary)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding()
        }
        .navigationTitle("Overview")
    }
}

struct CollectionRow: View { let collection: CollectionModel; var body: some View { HStack(spacing: 12) { Image(systemName: collection.icon).font(.title3).foregroundStyle(Color.accentColor).frame(width: 30); VStack(alignment: .leading) { Text(collection.name).font(.headline); Text(collection.caption).font(.caption).foregroundStyle(.secondary) } } } }
