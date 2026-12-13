# Stash (CollectionManager): Platform support

**Repository type:** Native app.

The project declares iPhone/iPad and Mac destinations. There is a separate Production scheme. Check signing and per-configuration minimums where they differ.

## Build settings observed in source

These are values found in checked-in configurations, not a release matrix. They can differ by target/configuration. Use the actual build settings for the app, extension, package or test under change.

- [project.pbxproj](../CollectionManager.xcodeproj/project.pbxproj): `SDKROOT = auto`, `SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"`, `TARGETED_DEVICE_FAMILY = "1,2"`, `IPHONEOS_DEPLOYMENT_TARGET = 26.0`, `MACOSX_DEPLOYMENT_TARGET = 26.6`.

## Source of truth

- [project.pbxproj](../CollectionManager.xcodeproj/project.pbxproj)
- [CollectionManager.xcscheme](../CollectionManager.xcodeproj/xcshareddata/xcschemes/CollectionManager.xcscheme)
- [Production.xcscheme](../CollectionManager.xcodeproj/xcshareddata/xcschemes/Production.xcscheme)
- [README.md](../README.md)

Do not raise or lower minimum versions, add device families, or imply shipping support as part of a documentation-only change. Gate newer APIs by availability when needed and test a fallback on the oldest supported destination. Only mark an integration supported after checking the relevant target and runtime.
