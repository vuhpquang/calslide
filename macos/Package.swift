// swift-tools-version:6.0
// CalSlide for macOS — a read-only calendar viewer you slide through.
// `swift build` / `swift test`; ./build.sh makes the signed .app and the DMG.
import PackageDescription

let package = Package(
    name: "CalSlide",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Shared updater / About / Settings shell, a git submodule (git submodule update --init).
        .package(path: "Vendor/app-shell"),
    ],
    targets: [
        // Pure rules (days, zoom, layout): Foundation + CoreGraphics only, no AppKit, no EventKit.
        .target(name: "CalSlideCore", path: "Sources/CalSlideCore"),
        .executableTarget(
            name: "CalSlide",
            dependencies: [
                "CalSlideCore",
                .product(name: "AppShellCore", package: "app-shell"),
                .product(name: "UpdaterKit", package: "app-shell"),
                .product(name: "AboutKit", package: "app-shell"),
                .product(name: "SettingsKit", package: "app-shell"),
                .product(name: "TelemetryKit", package: "app-shell"),
            ],
            path: "Sources/CalSlide",
            // Info.plist and the icon are copied into the .app by build.sh, not SwiftPM (no resource bundles).
            exclude: ["Resources"],
            linkerSettings: [.linkedFramework("EventKit")]
        ),
        .testTarget(name: "CalSlideCoreTests", dependencies: ["CalSlideCore"], path: "Tests/CalSlideCoreTests"),
        .testTarget(name: "CalSlideTests", dependencies: ["CalSlide", "CalSlideCore"], path: "Tests/CalSlideTests"),
    ],
    swiftLanguageModes: [.v6]
)
