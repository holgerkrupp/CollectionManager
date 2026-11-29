import Foundation

/// Injectable access to the existing local navigation preferences. Navigation
/// state stays in UserDefaults and is never part of the SwiftData/CloudKit
/// model. The injected initializer keeps unit tests away from the app domain.
struct NavigationPreferenceStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var startupBehavior: StartupNavigationBehavior {
        get {
            guard let rawValue = defaults.string(forKey: NavigationPreferences.startupBehaviorKey),
                  let behavior = StartupNavigationBehavior(rawValue: rawValue) else {
                return .continueWhereLeftOff
            }
            return behavior
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: NavigationPreferences.startupBehaviorKey)
        }
    }

    var lastDestination: NavigationDestination {
        get {
            NavigationDestination(rawValue: defaults.string(forKey: NavigationPreferences.lastDestinationKey) ?? NavigationDestination.overviewRawValue)
        }
        nonmutating set {
            defaults.set(newValue.rawValue, forKey: NavigationPreferences.lastDestinationKey)
        }
    }

    func recordExplicitDestination(_ destination: NavigationDestination) {
        lastDestination = destination
    }

    /// Use the current accessible collection IDs as the validity boundary. A
    /// missing or inaccessible saved collection resolves to the overview;
    /// collection ordering is never used as a fallback.
    func startupDestination(availableCollectionIDs: Set<UUID>) -> NavigationDestination {
        Self.startupDestination(
            behavior: startupBehavior,
            lastDestination: lastDestination,
            availableCollectionIDs: availableCollectionIDs
        )
    }

    static func startupDestination(
        behavior: StartupNavigationBehavior,
        lastDestination: NavigationDestination,
        availableCollectionIDs: Set<UUID>
    ) -> NavigationDestination {
        guard behavior == .continueWhereLeftOff else { return .overview }
        guard case .collection(let id) = lastDestination,
              availableCollectionIDs.contains(id) else {
            return .overview
        }
        return .collection(id)
    }
}

/// Value-only selection generation for asynchronous loads. AppStore can keep
/// this beside its selected destination and publish a load only when its token
/// still matches both the current destination and generation.
struct NavigationSelectionState: Equatable, Sendable {
    private(set) var destination: NavigationDestination = .overview
    private(set) var generation: UInt64 = 0

    mutating func beginSelection(_ destination: NavigationDestination) -> NavigationLoadToken {
        generation &+= 1
        self.destination = destination
        return NavigationLoadToken(destination: destination, generation: generation)
    }

    func accepts(_ token: NavigationLoadToken) -> Bool {
        token.destination == destination && token.generation == generation
    }
}

struct NavigationLoadToken: Equatable, Sendable {
    let destination: NavigationDestination
    let generation: UInt64
}
