// swift-tools-version: 5.10
import PackageDescription

// Only for the automated tests (Scripts/test.sh). The app is built by Notch.xcodeproj.
let package = Package(
    name: "OrbeTests",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "OrbeCore", path: "Notch",
                // Everything that needs the whole app. A new file missing here only causes a warning.
                exclude: [
                    "App/AppDelegate.swift", "App/AppEnvironment.swift", "App/NotchApp.swift",
                    "Motion", "Resources", "Services", "Settings", "Views", "Widgets", "Core/ActivityManager.swift",
                    "Core/AppIdentity.swift", "Core/HotKeyManager.swift", "Core/MouseTracker.swift",
                    "Core/NotchManager.swift", "Core/NotchPanel.swift", "Core/NotchState.swift",
                    "Core/PermissionManager.swift", "Core/ScreenManager.swift", "Core/StatusItemController.swift",
                    "Core/WidgetMetrics.swift", "DesignSystem/Colors.swift", "DesignSystem/Components.swift",
                    "DesignSystem/DynamicNotchShape.swift", "DesignSystem/Materials.swift", "DesignSystem/Orbe.swift",
                    "DesignSystem/Typography.swift", "DesignSystem/OrbeExtras.swift",
                    "Plugins/PluginService.swift", "Plugins/PluginWidget.swift",
                    "Plugins/PluginsSection.swift",
                ],
                sources: ["Plugins/Core", "App/AppMenu.swift", "Core/WidgetLayout.swift", "Core/WidgetGalleryLayout.swift", "DesignSystem/Spacing.swift", "Persistence/JSONStore.swift"]),
        .executableTarget(name: "PluginHostTool", dependencies: ["OrbeCore"], path: "Tests/PluginHostTool"),
        .testTarget(name: "OrbeCoreTests", dependencies: ["OrbeCore", "PluginHostTool"], path: "Tests/OrbeCoreTests"),
    ]
)
