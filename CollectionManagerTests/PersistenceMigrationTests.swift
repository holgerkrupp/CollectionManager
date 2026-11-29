import XCTest
import SwiftData
@testable import CollectionManager

@MainActor final class PersistenceMigrationTests: XCTestCase {
    func testAuditedFixtureOpensWithFrozenV1SchemaBeforeMigration() throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "CollectionManager", withExtension: "store"))
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("CollectionManager.store")
        try FileManager.default.copyItem(at: source, to: store)

        let container = try ModelContainer(
            for: Schema(CollectionManagerSchemaV1.models),
            configurations: ModelConfiguration(url: store, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let collection = try XCTUnwrap(context.fetch(FetchDescriptor<CollectionRecord>()).first)
        let item = try XCTUnwrap(context.fetch(FetchDescriptor<ItemRecord>()).first)

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CollectionMemberRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SyncMutationRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CloudSyncStateRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ItemRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ItemRatingRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ItemCommentRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WebSyncRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<EventRecord>()), 1)
        XCTAssertEqual(item.collectionID, collection.id)
        XCTAssertEqual(item.imageData, Data([1, 2, 3, 4]))
        XCTAssertTrue(item.metadataJSON.contains("retained"))
    }

    func testAuditedV1FixtureOpensWithoutDataLossAndExportsRecoverably() throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "CollectionManager", withExtension: "store"))
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("CollectionManager.store")
        try FileManager.default.copyItem(at: source, to: store)
        try verifyFixture(at: store)
        let exported = try PersistentStoreBootstrap.makeSafeExport(from: store, into: directory)
        try verifyFixture(at: exported.appendingPathComponent(store.lastPathComponent))
    }

    private func verifyFixture(at url: URL) throws {
        let container = try PersistentStoreBootstrap.makeContainer(at: url)
        let context = ModelContext(container)
        let collection = try XCTUnwrap(context.fetch(FetchDescriptor<CollectionRecord>()).first)
        XCTAssertEqual(collection.name, "Audited V1 fixture")
        let settings = try JSONDecoder().decode(CollectionSettingsPayload.self, from: Data(collection.settingsJSON.utf8))
        XCTAssertTrue(settings.barcodeRequired)
        XCTAssertEqual(settings.defaultStatusID, "stored")
        let item = try XCTUnwrap(context.fetch(FetchDescriptor<ItemRecord>()).first)
        XCTAssertEqual(item.collectionID, collection.id)
        XCTAssertEqual(item.imageData, Data([1,2,3,4]))
        XCTAssertTrue(item.metadataJSON.contains("retained"))
        let member = try XCTUnwrap(context.fetch(FetchDescriptor<CollectionMemberRecord>()).first)
        XCTAssertEqual(member.collectionID, collection.id)
        let rating = try XCTUnwrap(context.fetch(FetchDescriptor<ItemRatingRecord>()).first)
        XCTAssertEqual(rating.collectionID, collection.id)
        XCTAssertEqual(rating.itemID, item.id)
        XCTAssertEqual(rating.value, 4)
        let comment = try XCTUnwrap(context.fetch(FetchDescriptor<ItemCommentRecord>()).first)
        XCTAssertEqual(comment.collectionID, collection.id)
        XCTAssertEqual(comment.itemID, item.id)
        XCTAssertEqual(comment.text, "Retained comment")
        let event = try XCTUnwrap(context.fetch(FetchDescriptor<EventRecord>()).first)
        XCTAssertEqual(event.collectionID, collection.id)
        XCTAssertEqual(event.itemID, item.id)
        XCTAssertEqual(event.note, "Retained event")
        let webSync = try XCTUnwrap(context.fetch(FetchDescriptor<WebSyncRecord>()).first)
        XCTAssertEqual(webSync.collectionID, collection.id)
        XCTAssertEqual(webSync.urlString, "https://example.invalid/fixture")
        let mutation = try XCTUnwrap(context.fetch(FetchDescriptor<SyncMutationRecord>()).first)
        XCTAssertEqual(mutation.collectionID, collection.id)
        XCTAssertEqual(mutation.operation, "delete")
        let syncState = try XCTUnwrap(context.fetch(FetchDescriptor<CloudSyncStateRecord>()).first)
        XCTAssertEqual(syncState.collectionID, collection.id)
        XCTAssertEqual(syncState.privateChangeTokenData, Data([5,6]))
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
