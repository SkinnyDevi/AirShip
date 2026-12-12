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
		.library(
			name: "AirShipKit",
			targets: ["AirShipKit"]
		)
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
			name: "AirShipKit",
			dependencies: ["AirShipCoreBindings", "AirShipCoreFFI"],
			path: ".",
			exclude: [
				"Tests",
				"Info.plist",
				"InfoPlist.xcstrings",
				"README.md",
				"AirShipApp.swift",
				"AirShip.xcodeproj",
				"GoogleService-Info.plist",
				"Frameworks",
				"CoreBridge/Generated",
				"Firebase",
			],
			sources: [
				"Domain",
				"Localization",
				"CoreBridge",
				"Components",
				"Features",
			],
			resources: [
				.process("Resources")
			]
		),
		.testTarget(
			name: "AirShipKitTests",
			dependencies: ["AirShipKit"],
			path: "Tests"
		),
	]
)
