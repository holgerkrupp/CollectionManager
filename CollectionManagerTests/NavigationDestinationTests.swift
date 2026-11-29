import XCTest
import SwiftData
@testable import CollectionManager

final class NavigationDestinationTests: XCTestCase {
    func testDestinationRoundTripsAndInvalidValuesBecomeOverview() {
        let id = UUID()
        XCTAssertEqual(NavigationDestination(rawValue: NavigationDestination.collection(id).rawValue), .collection(id))
        XCTAssertEqual(NavigationDestination(rawValue: NavigationDestination.overviewRawValue), .overview)
        XCTAssertEqual(NavigationDestination(rawValue: "collection:not-a-uuid"), .overview)
        XCTAssertEqual(NavigationDestination(rawValue: "unknown"), .overview)
    }

    func testOverviewStartupNeverSelectsFirstCollection() async throws {
        try await withNavigationPreferences(startup: .overview, last: .overview) {
            let container = try makeContainer()
            let writer = AppStore()
            writer.configure(context: container.mainContext, container: container)
            XCTAssertTrue(writer.addCollection(name: "First", icon: "books.vertical", subtitle: ""))
            XCTAssertTrue(writer.addCollection(name: "Second", icon: "gamecontroller", subtitle: ""))

            let reopened = AppStore()
            reopened.configure(context: container.mainContext, container: container)
            reopened.loadCollections()

            XCTAssertEqual(reopened.navigationDestination, .overview)
            XCTAssertNil(reopened.selectedCollection)
        }
    }

    func testContinueRestoresOnlyAnExistingExplicitDestination() async throws {
        let container = try makeContainer()
        let writer = AppStore()
        writer.configure(context: container.mainContext, container: container)
        XCTAssertTrue(writer.addCollection(name: "First", icon: "books.vertical", subtitle: ""))
        XCTAssertTrue(writer.addCollection(name: "Second", icon: "gamecontroller", subtitle: ""))
        let secondID = try XCTUnwrap(writer.collections.last?.id)

        try await withNavigationPreferences(startup: .continueWhereLeftOff, last: .collection(secondID)) {
            let reopened = AppStore()
            reopened.configure(context: container.mainContext, container: container)
            reopened.loadCollections()
            XCTAssertEqual(reopened.navigationDestination, .collection(secondID))
            XCTAssertEqual(reopened.selectedCollection?.id, secondID)
        }

        try await withNavigationPreferences(startup: .continueWhereLeftOff, last: .collection(UUID())) {
            let missing = AppStore()
            missing.configure(context: container.mainContext, container: container)
            missing.loadCollections()
            XCTAssertEqual(missing.navigationDestination, .overview)
            XCTAssertNil(missing.selectedCollection)
        }
    }

    func testDeletingCurrentCollectionFallsBackToOverviewInsteadOfFirstCollection() async throws {
        try await withNavigationPreferences(startup: .continueWhereLeftOff, last: .overview) {
            let container = try makeContainer()
            let store = AppStore()
            store.configure(context: container.mainContext, container: container)
            XCTAssertTrue(store.addCollection(name: "First", icon: "books.vertical", subtitle: ""))
            XCTAssertTrue(store.addCollection(name: "Second", icon: "gamecontroller", subtitle: ""))
            let second = try XCTUnwrap(store.selectedCollection)

            await store.deleteCollection(second)

            XCTAssertEqual(store.navigationDestination, .overview)
            XCTAssertNil(store.selectedCollection)
            XCTAssertEqual(store.collections.count, 1)
        }
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Schema(CollectionManagerSchemaV2.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    private func withNavigationPreferences(
        startup: StartupNavigationBehavior,
        last: NavigationDestination,
        body: () async throws -> Void
    ) async throws {
        let defaults = ApplicationPreferences.defaults
        let oldStartup = defaults.object(forKey: NavigationPreferences.startupBehaviorKey)
        let oldLast = defaults.object(forKey: NavigationPreferences.lastDestinationKey)
        defer {
            if let oldStartup { defaults.set(oldStartup, forKey: NavigationPreferences.startupBehaviorKey) }
            else { defaults.removeObject(forKey: NavigationPreferences.startupBehaviorKey) }
            if let oldLast { defaults.set(oldLast, forKey: NavigationPreferences.lastDestinationKey) }
            else { defaults.removeObject(forKey: NavigationPreferences.lastDestinationKey) }
        }
        NavigationPreferences.startupBehavior = startup
        NavigationPreferences.lastDestination = last
        try await body()
    }
}
