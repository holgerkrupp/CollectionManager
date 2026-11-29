import Foundation

/// A stable, local-only destination for the library split view.
///
/// The overview is a real destination, not a proxy for an empty library. A
/// collection destination stores only its durable UUID so it remains valid
/// across sorting, synchronization and process relaunches.
enum NavigationDestination: Hashable, Codable, Sendable {
    case overview
    case collection(UUID)

    static let overviewRawValue = "overview"
    private static let collectionPrefix = "collection:"

    var rawValue: String {
        switch self {
        case .overview: Self.overviewRawValue
        case .collection(let id): Self.collectionPrefix + id.uuidString
        }
    }

    init(rawValue: String) {
        if rawValue == Self.overviewRawValue {
            self = .overview
        } else if rawValue.hasPrefix(Self.collectionPrefix),
                  let id = UUID(uuidString: String(rawValue.dropFirst(Self.collectionPrefix.count))) {
            self = .collection(id)
        } else {
            self = .overview
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum StartupNavigationBehavior: String, CaseIterable, Identifiable, Sendable {
    case continueWhereLeftOff = "continue"
    case overview

    var id: Self { self }
}

enum NavigationPreferences {
    static let startupBehaviorKey = "navigation.startupBehavior"
    static let lastDestinationKey = "navigation.lastDestination"

    static var startupBehavior: StartupNavigationBehavior {
        get {
            StartupNavigationBehavior(rawValue: ApplicationPreferences.defaults.string(forKey: startupBehaviorKey) ?? "") ?? .continueWhereLeftOff
        }
        set { ApplicationPreferences.defaults.set(newValue.rawValue, forKey: startupBehaviorKey) }
    }

    static var lastDestination: NavigationDestination {
        get { NavigationDestination(rawValue: ApplicationPreferences.defaults.string(forKey: lastDestinationKey) ?? NavigationDestination.overviewRawValue) }
        set { ApplicationPreferences.defaults.set(newValue.rawValue, forKey: lastDestinationKey) }
    }
}
