import XCTest
@testable import CollectionManager

final class NavigationPreferencesTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "CollectionManager-navigation-tests-" + UUID().uuidString
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }

    func testDefaultStartupBehaviorContinuesAndDestinationIsOverview() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = NavigationPreferenceStore(defaults: defaults)

        XCTAssertEqual(preferences.startupBehavior, .continueWhereLeftOff)
        XCTAssertEqual(preferences.lastDestination, .overview)
    }

    func testPreferenceAndDestinationRoundTripUsesInjectedPreferenceDomain() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = NavigationPreferenceStore(defaults: defaults)
        let id = UUID()

        preferences.startupBehavior = .overview
        preferences.recordExplicitDestination(.collection(id))

        let reloaded = NavigationPreferenceStore(defaults: defaults)
        XCTAssertEqual(reloaded.startupBehavior, .overview)
        XCTAssertEqual(reloaded.lastDestination, .collection(id))
        XCTAssertEqual(defaults.string(forKey: NavigationPreferences.startupBehaviorKey), "overview")
        XCTAssertEqual(defaults.string(forKey: NavigationPreferences.lastDestinationKey), "collection:" + id.uuidString)
    }

    func testInvalidUUIDAndMissingCollectionFallBackToOverview() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = NavigationPreferenceStore(defaults: defaults)
        let id = UUID()

        defaults.set("collection:not-a-uuid", forKey: NavigationPreferences.lastDestinationKey)
        XCTAssertEqual(preferences.lastDestination, .overview)
        XCTAssertEqual(preferences.startupDestination(availableCollectionIDs: [id]), .overview)

        preferences.recordExplicitDestination(.collection(id))
        XCTAssertEqual(preferences.startupDestination(availableCollectionIDs: []), .overview)
        XCTAssertEqual(preferences.startupDestination(availableCollectionIDs: [id]), .collection(id))

        preferences.startupBehavior = .overview
        XCTAssertEqual(preferences.startupDestination(availableCollectionIDs: [id]), .overview)
    }

    func testRapidSelectionRejectsStaleLoadAfterNewerSelection() {
        var state = NavigationSelectionState()
        let firstID = UUID()
        let secondID = UUID()

        let firstLoad = state.beginSelection(.collection(firstID))
        let secondLoad = state.beginSelection(.collection(secondID))

        XCTAssertFalse(state.accepts(firstLoad))
        XCTAssertTrue(state.accepts(secondLoad))
        XCTAssertEqual(state.destination, .collection(secondID))
    }

    func testOverviewSelectionInvalidatesEarlierCollectionLoad() {
        var state = NavigationSelectionState()
        let collectionLoad = state.beginSelection(.collection(UUID()))
        let overviewLoad = state.beginSelection(.overview)

        XCTAssertFalse(state.accepts(collectionLoad))
        XCTAssertTrue(state.accepts(overviewLoad))
        XCTAssertEqual(state.destination, .overview)
    }
}
