# Stash (CollectionManager): Integration definitions

Separate local edits, iCloud collaboration and product/image lookup. Respect share roles and record the origin of fetched images.

## Capability evidence

These are declarations, not proof of provisioning, runtime success, App Review approval or production availability.

- [CollectionManager-Debug.entitlements](../CollectionManager/CollectionManager-Debug.entitlements)
- [CollectionManager.entitlements](../CollectionManager/CollectionManager.entitlements)

Observed entitlement keys include `com.apple.developer.icloud-container-environment`, `com.apple.developer.icloud-services`, `com.apple.developer.ubiquity-kvstore-identifier`.

Privacy manifest: [PrivacyInfo.xcprivacy](../CollectionManager/PrivacyInfo.xcprivacy).

## Definition required for a new integration

Record the user entry point; supported target and build type; input/output and data owner; permissions, secrets and retention; whether the action reads or writes; denial, offline and cancellation behavior; and an automated and real-device or service validation step as applicable. Never place secrets or personal fixture data in documentation. Treat App Intents, Shortcuts, MCP, widgets, Handoff and deep links as opt-in work, not requirements or enabled features.
