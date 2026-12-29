// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CodexUsageMonitor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CodexUsageMonitor", targets: ["CodexUsageMonitor"]),
        .executable(name: "ClaudeStatusLineRelay", targets: ["ClaudeStatusLineRelay"]),
        .executable(name: "ClaudeBrowserNativeHost", targets: ["ClaudeBrowserNativeHost"]),
        .executable(name: "UMASafariBridgeHost", targets: ["UMASafariBridgeHost"]),
        .executable(name: "AUVChromeBridge", targets: ["AUVChromeBridge"]),
        .executable(name: "AUVSettings", targets: ["AUVSettings"]),
        .executable(name: "PreviewRendererTool", targets: ["PreviewRendererTool"]),
        .executable(name: "HESectoriumControl", targets: ["HESectoriumControl"])
    ],
    targets: [
        .target(
            name: "ClaudeStatusLineCore",
            path: "Sources/ClaudeStatusLineCore"
        ),
        .target(
            name: "HESectoriumCore",
            path: "Sources/HESectoriumCore"
        ),
        .target(
            name: "HESectoriumRuntime",
            dependencies: ["HESectoriumCore"],
            path: "Sources/HESectoriumRuntime",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(
            name: "HESectoriumCLI",
            dependencies: ["HESectoriumCore", "HESectoriumRuntime"],
            path: "Sources/HESectoriumCLI"
        ),
        .executableTarget(
            name: "HESectoriumControl",
            dependencies: ["HESectoriumCore", "HESectoriumRuntime", "HESectoriumCLI"],
            path: "Sources/HESectoriumControl"
        ),
        .executableTarget(
            name: "HESectoriumControlTestHarness",
            dependencies: ["HESectoriumCore", "HESectoriumRuntime", "HESectoriumCLI"],
            path: "Tests/HESectoriumControlTestHarness"
        ),
        .executableTarget(
            name: "ClaudeStatusLineRelay",
            dependencies: ["ClaudeStatusLineCore"],
            path: "Sources/ClaudeStatusLineRelay"
        ),
        .target(
            name: "ClaudeBrowserBridgeProtocol",
            path: "Sources/ClaudeBrowserBridgeProtocol"
        ),
        .target(
            name: "ClaudeBrowserNativeHostCore",
            dependencies: ["ClaudeBrowserBridgeProtocol"],
            path: "Sources/ClaudeBrowserNativeHostCore"
        ),
        .target(
            name: "ClaudeSafariHostIPC",
            dependencies: ["ClaudeBrowserBridgeProtocol"],
            path: "Sources/ClaudeSafariHostIPC"
        ),
        .executableTarget(
            name: "UMASafariBridgeHost",
            dependencies: [
                "ClaudeBrowserBridgeProtocol",
                "ClaudeBrowserNativeHostCore",
                "ClaudeSafariHostIPC",
            ],
            path: "Sources/UMASafariBridgeHost"
        ),
        // The program Google Chrome starts for AUV's extension
        // (BrowserExtension/Chrome). It answers AUV as the Safari Bridge does.
        .target(
            name: "AUVChromeBridgeCore",
            dependencies: [
                "ClaudeBrowserBridgeProtocol",
                "ClaudeBrowserNativeHostCore",
                "ClaudeSafariHostIPC",
            ],
            path: "Sources/AUVChromeBridgeCore"
        ),
        .executableTarget(
            name: "AUVChromeBridge",
            dependencies: [
                "AUVChromeBridgeCore",
                "ClaudeBrowserBridgeProtocol",
            ],
            path: "Sources/AUVChromeBridge"
        ),
        .executableTarget(
            name: "ClaudeBrowserNativeHost",
            dependencies: [
                "ClaudeBrowserNativeHostCore",
                "ClaudeBrowserBridgeProtocol",
            ],
            path: "Sources/ClaudeBrowserNativeHost"
        ),
        .target(
            name: "CodexUsageUI",
            dependencies: [
                "ClaudeStatusLineCore",
                "ClaudeBrowserBridgeProtocol",
                "ClaudeBrowserNativeHostCore",
                "ClaudeSafariHostIPC",
                "HESectoriumRuntime",
            ],
            path: "Sources/CodexUsageUI",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "CodexUsageMonitor",
            dependencies: ["CodexUsageUI", "HESectoriumRuntime"],
            path: "Sources/CodexUsageMonitor"
        ),
        // Settings' own icon in the Dock: AUVSettings.app inside AUV.app.
        .executableTarget(
            name: "AUVSettings",
            path: "Sources/AUVSettingsDock"
        ),
        .executableTarget(
            name: "PreviewRendererTool",
            dependencies: ["CodexUsageUI"],
            path: "Sources/PreviewRendererTool"
        ),
        .target(
            name: "TestHostEventLoop",
            path: "Tests/TestSupport/TestHostEventLoop",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        .testTarget(
            name: "CodexUsageUITests",
            dependencies: [
                "ClaudeStatusLineCore",
                "ClaudeBrowserBridgeProtocol",
                "ClaudeBrowserNativeHostCore",
                "CodexUsageUI",
                "CodexUsageMonitor",
                "TestHostEventLoop",
            ],
            path: "Tests/CodexUsageUITests",
            resources: [.process("Fixtures/ThreadOS")]
        ),
        .testTarget(
            name: "ClaudeBrowserBridgeCoreTests",
            dependencies: [
                "AUVChromeBridgeCore",
                "ClaudeBrowserBridgeProtocol",
                "ClaudeBrowserNativeHostCore",
                "ClaudeSafariHostIPC",
            ],
            path: "Tests/ClaudeBrowserBridgeCoreTests"
        ),
        .testTarget(
            name: "HESectoriumCoreTests",
            dependencies: ["HESectoriumCore"],
            path: "Tests/HESectoriumCoreTests"
        ),
        .testTarget(
            name: "HESectoriumRuntimeTests",
            dependencies: ["HESectoriumRuntime", "HESectoriumCore", "HESectoriumCLI"],
            path: "Tests/HESectoriumRuntimeTests"
        )
    ]
)
