import XCTest
@testable import CollectionManager

final class ApplicationPreferencesTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "CollectionManager-filter-preferences-tests-" + UUID().uuidString
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }

    func testCollectionFilterPreferencesRoundTripIncludesEveryQueryControl() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = CollectionFilterPreferenceStore(defaults: defaults)
        let collectionID = UUID()
        let preferences = CollectionFilterPreferences(
            searchText: "  needle  ",
            selectedState: .stored,
            selectedBrand: "Acme",
            sort: .metadata(fieldID: UUID(), direction: .descending)
        )

        store.save(preferences, for: collectionID)

        XCTAssertEqual(store.preferences(for: collectionID), preferences)
    }

    func testCollectionFilterPreferencesAreIsolatedByCollectionID() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = CollectionFilterPreferenceStore(defaults: defaults)
        let firstID = UUID()
        let secondID = UUID()
        let first = CollectionFilterPreferences(searchText: "first")

        store.save(first, for: firstID)

        XCTAssertEqual(store.preferences(for: firstID), first)
        XCTAssertEqual(store.preferences(for: secondID), CollectionFilterPreferences())
    }

    func testMissingAndCorruptCollectionFilterPreferencesUseDefaults() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = CollectionFilterPreferenceStore(defaults: defaults)
        let collectionID = UUID()

        XCTAssertEqual(store.preferences(for: collectionID), CollectionFilterPreferences())
        defaults.set(Data("not-json".utf8), forKey: "collection.filter." + collectionID.uuidString)
        XCTAssertEqual(store.preferences(for: collectionID), CollectionFilterPreferences())
    }

    func testRemoveCollectionFilterPreferencesRestoresDefaults() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = CollectionFilterPreferenceStore(defaults: defaults)
        let collectionID = UUID()
        store.save(CollectionFilterPreferences(searchText: "needle"), for: collectionID)

        store.removePreferences(for: collectionID)

        XCTAssertEqual(store.preferences(for: collectionID), CollectionFilterPreferences())
    }
}
