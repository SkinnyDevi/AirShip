import Foundation
import SwiftUI

// -----------------------------------------------------------------------------
// 1. Appearance Mode & Resolved Scheme
// -----------------------------------------------------------------------------

public enum AppearanceMode: String, CaseIterable, Identifiable, Equatable, Sendable {
	case auto
	case light
	case dark

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .auto:
			return "Auto"
		case .light:
			return "Light"
		case .dark:
			return "Dark"
		}
	}

	public var systemIconName: String {
		switch self {
		case .auto:
			return "circle.lefthalf.filled"
		case .light:
			return "sun.max.fill"
		case .dark:
			return "moon.fill"
		}
	}

	public var preferredColorScheme: ColorScheme? {
		switch self {
		case .auto:
			return nil
		case .light:
			return .light
		case .dark:
			return .dark
		}
	}
}

public enum ResolvedAppearanceScheme: Equatable, Sendable {
	case light
	case dark
}

// -----------------------------------------------------------------------------
// 2. Pure Scheme Resolution & Luminance Helpers
// -----------------------------------------------------------------------------

public func resolvedAppearanceScheme(
	for mode: AppearanceMode,
	systemScheme: ResolvedAppearanceScheme
) -> ResolvedAppearanceScheme {
	switch mode {
	case .auto:
		return systemScheme
	case .light:
		return .light
	case .dark:
		return .dark
	}
}

private func linearizedColorChannel(_ channelValue: Double) -> Double {
	if channelValue <= 0.03928 {
		return channelValue / 12.92
	}
	return pow((channelValue + 0.055) / 1.055, 2.4)
}

// -----------------------------------------------------------------------------
// 3. Adaptive Color Palette Tokens
// -----------------------------------------------------------------------------

public struct RGBAColorComponents: Equatable, Sendable {
	public let red: Double
	public let green: Double
	public let blue: Double
	public let alpha: Double

	public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
		self.red = red
		self.green = green
		self.blue = blue
		self.alpha = alpha
	}

	public var relativeLuminance: Double {
		let linearRed = linearizedColorChannel(red)
		let linearGreen = linearizedColorChannel(green)
		let linearBlue = linearizedColorChannel(blue)
		return (0.2126 * linearRed) + (0.7152 * linearGreen) + (0.0722 * linearBlue)
	}
}

public struct AirShipColorPalette: Equatable, Sendable {
	public let primaryBackground: RGBAColorComponents
	public let secondaryCardBackground: RGBAColorComponents
	public let accentCyan: RGBAColorComponents
	public let accentHeart: RGBAColorComponents
	public let textPrimary: RGBAColorComponents
	public let textSecondary: RGBAColorComponents
	public let onAccentForeground: RGBAColorComponents

	public static let dark = AirShipColorPalette(
		primaryBackground: RGBAColorComponents(red: 0.08, green: 0.09, blue: 0.12),
		secondaryCardBackground: RGBAColorComponents(red: 0.14, green: 0.16, blue: 0.20),
		accentCyan: RGBAColorComponents(red: 0.0, green: 0.85, blue: 0.95),
		accentHeart: RGBAColorComponents(red: 0.98, green: 0.26, blue: 0.42),
		textPrimary: RGBAColorComponents(red: 1.0, green: 1.0, blue: 1.0),
		textSecondary: RGBAColorComponents(red: 0.70, green: 0.70, blue: 0.70),
		onAccentForeground: RGBAColorComponents(red: 0.08, green: 0.09, blue: 0.12)
	)

	public static let light = AirShipColorPalette(
		primaryBackground: RGBAColorComponents(red: 0.95, green: 0.96, blue: 0.98),
		secondaryCardBackground: RGBAColorComponents(red: 1.0, green: 1.0, blue: 1.0),
		accentCyan: RGBAColorComponents(red: 0.0, green: 0.56, blue: 0.72),
		accentHeart: RGBAColorComponents(red: 0.88, green: 0.16, blue: 0.34),
		textPrimary: RGBAColorComponents(red: 0.09, green: 0.11, blue: 0.15),
		textSecondary: RGBAColorComponents(red: 0.38, green: 0.42, blue: 0.49),
		onAccentForeground: RGBAColorComponents(red: 1.0, green: 1.0, blue: 1.0)
	)

	public static func palette(for scheme: ResolvedAppearanceScheme) -> AirShipColorPalette {
		switch scheme {
		case .light:
			return .light
		case .dark:
			return .dark
		}
	}
}
