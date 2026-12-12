// swift-tools-version: 6.2
import PackageDescription

let package = Package(
	name: "AirShipKit",
	defaultLocalization: "en",
	platforms: [
		.iOS(.v26),
		.macOS(.v26),
	],
	products: [
		.library(name: "AirShipDomain", targets: ["AirShipDomain"]),
		.library(name: "AirShipDesignSystem", targets: ["AirShipDesignSystem"]),
		.library(name: "AirShipCoreBridge", targets: ["AirShipCoreBridge"]),
		.library(name: "FeatureTransfer", targets: ["FeatureTransfer"]),
		.library(name: "FeatureTrustList", targets: ["FeatureTrustList"]),
		.library(name: "FeatureAuth", targets: ["FeatureAuth"]),
		.library(name: "FeatureSettings", targets: ["FeatureSettings"]),
	],
	targets: [
		.binaryTarget(
			name: "AirShipCoreFFI",
			path: "Frameworks/AirShipCoreFFI.xcframework"
		),
		.target(
			name: "AirShipCoreBindings",
			dependencies: ["AirShipCoreFFI"],
			path: "CoreBridge/Generated",
			swiftSettings: [
				.swiftLanguageMode(.v5)
			]
		),
		.target(
			name: "AirShipDomain",
			dependencies: [],
			path: "Domain",
			resources: [
				.process("Resources")
			]
		),
		.target(
			name: "AirShipDesignSystem",
			dependencies: ["AirShipDomain"],
			path: "Components",
			resources: [
				.process("Resources")
			]
		),
		.target(
			name: "AirShipCoreBridge",
			dependencies: ["AirShipDomain", "AirShipCoreBindings", "AirShipCoreFFI"],
			path: "CoreBridge",
			exclude: [
				"Generated",
				"Native",
			]
		),
		.target(
			name: "FeatureTransfer",
			dependencies: ["AirShipDomain", "AirShipDesignSystem"],
			path: "Features/Transfer"
		),
		.target(
			name: "FeatureTrustList",
			dependencies: ["AirShipDomain", "AirShipDesignSystem"],
			path: "Features/TrustList"
		),
		.target(
			name: "FeatureAuth",
			dependencies: ["AirShipDomain", "AirShipDesignSystem"],
			path: "Features/Auth"
		),
		.target(
			name: "FeatureSettings",
			dependencies: ["AirShipDomain", "AirShipDesignSystem"],
			path: "Features/Settings"
		),
		.target(
			name: "AirShipLegacyNative",
			dependencies: ["AirShipDomain", "AirShipCoreBridge"],
			path: "CoreBridge/Native"
		),
		.target(
			name: "AirShipTestSupport",
			dependencies: ["AirShipDomain"],
			path: "Tests/Support"
		),
		.testTarget(
			name: "DomainTests",
			dependencies: [
				"AirShipDomain",
				"AirShipDesignSystem",
				"AirShipCoreBridge",
				"FeatureTransfer",
				"FeatureTrustList",
				"FeatureSettings",
				"FeatureAuth",
				"AirShipTestSupport",
			],
			path: "Tests/DomainTests"
		),
		.testTarget(
			name: "CoreBridgeTests",
			dependencies: [
				"AirShipDomain",
				"AirShipCoreBridge",
				"AirShipLegacyNative",
				"FeatureTransfer",
				"FeatureSettings",
				"AirShipTestSupport",
			],
			path: "Tests/CoreBridgeTests"
		),
		.testTarget(
			name: "TransferFeatureTests",
			dependencies: [
				"AirShipDomain",
				"AirShipDesignSystem",
				"FeatureTransfer",
				"FeatureTrustList",
				"FeatureSettings",
				"AirShipCoreBridge",
				"AirShipLegacyNative",
				"AirShipTestSupport",
			],
			path: "Tests/TransferFeatureTests"
		),
		.testTarget(
			name: "TrustListFeatureTests",
			dependencies: [
				"AirShipDomain",
				"AirShipDesignSystem",
				"FeatureTrustList",
				"FeatureTransfer",
				"FeatureSettings",
				"AirShipCoreBridge",
				"AirShipTestSupport",
			],
			path: "Tests/TrustListFeatureTests"
		),
		.testTarget(
			name: "SettingsFeatureTests",
			dependencies: [
				"AirShipDomain",
				"AirShipDesignSystem",
				"FeatureSettings",
				"AirShipCoreBridge",
				"AirShipTestSupport",
			],
			path: "Tests/SettingsFeatureTests"
		),
		.testTarget(
			name: "AuthFeatureTests",
			dependencies: [
				"AirShipDomain",
				"AirShipDesignSystem",
				"FeatureAuth",
				"FeatureTrustList",
				"FeatureSettings",
				"AirShipCoreBridge",
				"AirShipTestSupport",
			],
			path: "Tests/AuthFeatureTests"
		),
	]
)
