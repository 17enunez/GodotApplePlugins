// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .unsafeFlags([
        "-Xfrontend", "-internalize-at-link",
        "-Xfrontend", "-lto=llvm-full",
        "-Xfrontend", "-conditional-runtime-records"
    ])
]

let linkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-dead_strip"])
]

let runtimeDependency: Target.Dependency = .product(
    name: "SwiftGodotRuntime",
    package: "SwiftGodot"
)

func docResource(_ name: String) -> Resource {
    .embedInCode("../../doc_classes/\(name).xml")
}

let avFoundationDocResources = [
    "AVAudioSession",
].map(docResource)

let foundationDocResources = [
    "AppleFilePicker",
    "AppleURL",
    "Foundation",
    "SignalProxy",
].map(docResource)

let gameCenterDocResources = [
    "GKAccessPoint",
    "GKAchievement",
    "GKAchievementChallenge",
    "GKAchievementDescription",
    "GKChallenge",
    "GKChallengeDefinition",
    "GKError",
    "GKGameActivity",
    "GKGameActivityDefinition",
    "GKGameCenterViewController",
    "GKInvite",
    "GKLeaderboard",
    "GKLeaderboardEntry",
    "GKLeaderboardScore",
    "GKLeaderboardSet",
    "GKLocalPlayer",
    "GKMatch",
    "GKMatchRequest",
    "GKMatchmaker",
    "GKMatchmakerViewController",
    "GKNotificationBanner",
    "GKPlayer",
    "GKSavedGame",
    "GKScoreChallenge",
    "GKTurnBasedExchange",
    "GKTurnBasedExchangeReply",
    "GKTurnBasedMatch",
    "GKTurnBasedMatchmakerViewController",
    "GKTurnBasedParticipant",
    "GKVoiceChat",
    "GameCenterManager",
].map(docResource)

let storeKitDocResources = [
    "ProductView",
    "StoreKitManager",
    "StoreProduct",
    "StoreProductPaymentMode",
    "StoreProductPurchaseOption",
    "StoreProductSubscriptionOffer",
    "StoreProductSubscriptionPeriod",
    "StoreSubscriptionInfo",
    "StoreSubscriptionInfoRenewalInfo",
    "StoreSubscriptionInfoStatus",
    "StoreTransaction",
    "StoreView",
    "SubscriptionOfferView",
    "SubscriptionStoreView",
].map(docResource)

let authenticationServicesDocResources = [
    "ASAuthorizationAppleIDCredential",
    "ASAuthorizationController",
    "ASPasswordCredential",
    "ASWebAuthenticationSession",
].map(docResource)

let arKitDocResources = [
    "ARAnchor",
    "ARBodyAnchor",
    "ARBodySkeleton",
    "ARBodyTrackingConfiguration",
    "ARCamera",
    "ARCoachingOverlay",
    "ARCollaborationData",
    "AREnvironmentProbeAnchor",
    "ARFaceAnchor",
    "ARFrame",
    "ARGeoAnchor",
    "ARGeoTrackingConfiguration",
    "ARHandAnchor",
    "ARHandSkeleton",
    "ARImageAnchor",
    "ARLightEstimate",
    "ARMeshAnchor",
    "ARPlaneAnchor",
    "ARPointCloud",
    "ARRaycastQuery",
    "ARRaycastResult",
    "ARSession",
    "ARTrackedRaycast",
    "ARWorldMap",
    "ARWorldTrackingConfiguration",
].map(docResource)

let coreMotionDocResources = [
    "CMAbsoluteAltitudeData",
    "CMAccelerometerData",
    "CMAltimeter",
    "CMAltitudeData",
    "CMDeviceMotion",
    "CMGyroData",
    "CMHeadphoneMotionManager",
    "CMMagnetometerData",
    "CMMotionActivity",
    "CMMotionActivityManager",
    "CMMotionManager",
    "CMPedometer",
    "CMPedometerData",
].map(docResource)

func pluginTarget(name: String, path: String, exclude: [String] = [], resources: [Resource] = []) -> Target {
    .target(
        name: name,
        dependencies: [runtimeDependency],
        path: path,
        exclude: exclude,
        resources: resources,
        swiftSettings: swiftSettings,
        linkerSettings: linkerSettings
    )
}

let package = Package(
    name: "GodotApplePlugins",
    platforms: [
        .iOS(.v17),
        .macOS("14.0"),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "GodotApplePlugins",
            type: .dynamic,
            targets: ["GodotApplePlugins"]
        ),
        .library(
            name: "GodotApplePluginsAVFoundation",
            type: .dynamic,
            targets: ["GodotApplePluginsAVFoundation"]
        ),
        .library(
            name: "GodotApplePluginsFoundation",
            type: .dynamic,
            targets: ["GodotApplePluginsFoundation"]
        ),
        .library(
            name: "GodotApplePluginsGameCenter",
            type: .dynamic,
            targets: ["GodotApplePluginsGameCenter"]
        ),
        .library(
            name: "GodotApplePluginsStoreKit",
            type: .dynamic,
            targets: ["GodotApplePluginsStoreKit"]
        ),
        .library(
            name: "GodotApplePluginsAuthenticationServices",
            type: .dynamic,
            targets: ["GodotApplePluginsAuthenticationServices"]
        ),
        .library(
            name: "GodotApplePluginsARKit",
            type: .dynamic,
            targets: ["GodotApplePluginsARKit"]
        ),
        .library(
            name: "GodotApplePluginsCoreMotion",
            type: .dynamic,
            targets: ["GodotApplePluginsCoreMotion"]
        ),
        // BudgetBank fork
        .library(
            name: "GodotApplePluginsBudgetBankNative",
            type: .dynamic,
            targets: ["GodotApplePluginsBudgetBankNative"]
        ),
        .executable(
            name: "GodotApplePluginsStubGenerator",
            targets: ["GodotApplePluginsStubGenerator"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftGodot", revision: "f528ba67accbe3cca06c1d401c8f9d7c17022f63"),
        // BudgetBank fork: Plaid Link SDK for BudgetBankNative (Phase 5). Pinned:
        // 7.2.0 (2026-09-22); LinkKit is a dynamic framework, shipped next to the
        // module by `make budgetbank-package` and embedded via the .gdextension.
        .package(url: "https://github.com/plaid/plaid-link-ios-spm.git", exact: "7.2.0")
        // For local development:
        //.package(path: "../SwiftGodot")
    ],
    targets: [
        .target(
            name: "GodotApplePlugins",
            dependencies: [
                runtimeDependency,
                "GodotApplePluginsAVFoundation",
                "GodotApplePluginsFoundation",
                "GodotApplePluginsGameCenter",
                "GodotApplePluginsStoreKit",
                "GodotApplePluginsAuthenticationServices",
                "GodotApplePluginsARKit",
                "GodotApplePluginsCoreMotion",
            ],
            path: "Sources/GodotApplePlugins",
            swiftSettings: swiftSettings,
            linkerSettings: linkerSettings
        ),
        pluginTarget(
            name: "GodotApplePluginsAVFoundation",
            path: "Sources/GodotAVFoundation",
            resources: avFoundationDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsFoundation",
            path: "Sources/GodotFoundation",
            resources: foundationDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsGameCenter",
            path: "Sources/GodotGameCenter",
            exclude: [
                "Entitlements.md",
                "GameCenterGuide.md",
            ],
            resources: gameCenterDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsStoreKit",
            path: "Sources/GodotStoreKit",
            resources: storeKitDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsAuthenticationServices",
            path: "Sources/GodotAuthenticationServices",
            exclude: ["AuthenticationServicesGuide.md"],
            resources: authenticationServicesDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsARKit",
            path: "Sources/GodotARKit",
            exclude: ["ARKitGuide.md"],
            resources: arKitDocResources
        ),
        pluginTarget(
            name: "GodotApplePluginsCoreMotion",
            path: "Sources/GodotCoreMotion",
            exclude: ["CoreMotionGuide.md"],
            resources: coreMotionDocResources
        ),
        // BudgetBank fork: review prompt, keyboard caret hook, Plaid Link (see Sources/GodotBudgetBankNative)
        .target(
            name: "GodotApplePluginsBudgetBankNative",
            dependencies: [
                runtimeDependency,
                .product(name: "LinkKit", package: "plaid-link-ios-spm", condition: .when(platforms: [.iOS])),
            ],
            path: "Sources/GodotBudgetBankNative",
            // Without -conditional-runtime-records: together with -dead_strip it leaves
            // our UIKit subclasses out of the class list iOS reads, and the app crashes
            // with "no class for metaclass" (Plaid's window, iPhone 2026-12-30).
            // `make budgetbank-package` checks the list.
            swiftSettings: [.unsafeFlags(["-Xfrontend", "-internalize-at-link", "-Xfrontend", "-lto=llvm-full"])],
            linkerSettings: linkerSettings
        ),
        .executableTarget(
            name: "GodotApplePluginsStubGenerator"
        ),
    ]
)
