import Foundation

/// Production preferences keep their existing domain. UI fixtures use a stable
/// private suite so values can change and survive relaunch without overriding
/// mutable keys through the process argument domain.
enum ApplicationPreferences {
    static let defaults: UserDefaults = {
        #if DEBUG
        let process = ProcessInfo.processInfo
        if process.arguments.contains("--ui-testing"),
           let name = process.environment["CM_TEST_STORE_NAME"], UUID(uuidString: name) != nil,
           let isolated = UserDefaults(suiteName: "CollectionManager-UI-preferences-" + name) {
            if isolated.object(forKey: "onboarding.hasCompleted") == nil {
                isolated.set(process.environment["CM_TEST_ONBOARDING"] != "show", forKey: "onboarding.hasCompleted")
            }
            return isolated
        }
        #endif
        return .standard
    }()

    /// Returns a view over the same isolated defaults domain used by the app.
    /// Tests can inject a suite without changing the production preference
    /// selection or the UI-testing isolation rules above.
    static var navigationStore: NavigationPreferenceStore {
        NavigationPreferenceStore(defaults: defaults)
    }

    /// Returns the local, device-only collection filter preferences.
    static var collectionFilterStore: CollectionFilterPreferenceStore {
        CollectionFilterPreferenceStore(defaults: defaults)
    }
}

/// The query controls that should be restored when a collection is reopened.
/// This deliberately contains no collection data and is never synchronized.
struct CollectionFilterPreferences: Equatable, Sendable {
    var searchText = ""
    var selectedState: ItemState?
    var selectedBrand: String?
    var sort: ItemSort = .updatedDescending
}

/// Injectable local persistence for one collection's query controls.
///
/// Each collection gets its own UserDefaults key so deleting or corrupting one
/// saved filter cannot affect another collection. Unknown or invalid stored
/// values resolve to the default query instead of preventing the collection
/// from opening.
struct CollectionFilterPreferenceStore {
    let defaults: UserDefaults

    private static let keyPrefix = "collection.filter."

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func preferences(for collectionID: UUID) -> CollectionFilterPreferences {
        guard let data = defaults.data(forKey: Self.key(for: collectionID)),
              let stored = try? JSONDecoder().decode(StoredCollectionFilter.self, from: data) else {
            return CollectionFilterPreferences()
        }
        return stored.preferences
    }

    func save(_ preferences: CollectionFilterPreferences, for collectionID: UUID) {
        guard let data = try? JSONEncoder().encode(StoredCollectionFilter(preferences: preferences)) else { return }
        defaults.set(data, forKey: Self.key(for: collectionID))
    }

    func removePreferences(for collectionID: UUID) {
        defaults.removeObject(forKey: Self.key(for: collectionID))
    }

    private static func key(for collectionID: UUID) -> String {
        keyPrefix + collectionID.uuidString
    }

    private struct StoredCollectionFilter: Codable {
        let searchText: String
        let selectedState: String?
        let selectedBrand: String?
        let sort: StoredSort

        init(preferences: CollectionFilterPreferences) {
            searchText = preferences.searchText
            selectedState = preferences.selectedState?.rawValue
            selectedBrand = preferences.selectedBrand
            sort = StoredSort(preferences.sort)
        }

        var preferences: CollectionFilterPreferences {
            CollectionFilterPreferences(
                searchText: searchText,
                selectedState: selectedState.map(ItemState.init(rawValue:)),
                selectedBrand: selectedBrand,
                sort: sort.itemSort
            )
        }
    }

    private enum StoredSort: Codable {
        case updatedDescending
        case titleAscending
        case dateAscending
        case dateDescending
        case metadata(fieldID: UUID, direction: SortDirection)

        init(_ sort: ItemSort) {
            switch sort {
            case .updatedDescending: self = .updatedDescending
            case .titleAscending: self = .titleAscending
            case .dateAscending: self = .dateAscending
            case .dateDescending: self = .dateDescending
            case .metadata(let fieldID, let direction): self = .metadata(fieldID: fieldID, direction: direction)
            }
        }

        var itemSort: ItemSort {
            switch self {
            case .updatedDescending: .updatedDescending
            case .titleAscending: .titleAscending
            case .dateAscending: .dateAscending
            case .dateDescending: .dateDescending
            case .metadata(let fieldID, let direction): .metadata(fieldID: fieldID, direction: direction)
            }
        }

        private enum CodingKeys: String, CodingKey { case kind, fieldID, direction }

        private enum Kind: String, Codable {
            case updatedDescending, titleAscending, dateAscending, dateDescending, metadata
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Kind.self, forKey: .kind) {
            case .updatedDescending: self = .updatedDescending
            case .titleAscending: self = .titleAscending
            case .dateAscending: self = .dateAscending
            case .dateDescending: self = .dateDescending
            case .metadata:
                self = .metadata(
                    fieldID: try container.decode(UUID.self, forKey: .fieldID),
                    direction: try Self.decodeDirection(rawValue: try container.decode(String.self, forKey: .direction))
                )
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .updatedDescending: try container.encode(Kind.updatedDescending, forKey: .kind)
            case .titleAscending: try container.encode(Kind.titleAscending, forKey: .kind)
            case .dateAscending: try container.encode(Kind.dateAscending, forKey: .kind)
            case .dateDescending: try container.encode(Kind.dateDescending, forKey: .kind)
            case .metadata(let fieldID, let direction):
                try container.encode(Kind.metadata, forKey: .kind)
                try container.encode(fieldID, forKey: .fieldID)
                try container.encode(direction.rawValue, forKey: .direction)
            }
        }

        private static func decodeDirection(rawValue: String) throws -> SortDirection {
            guard let direction = SortDirection(rawValue: rawValue) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Unknown sort direction"))
            }
            return direction
        }
    }
}
