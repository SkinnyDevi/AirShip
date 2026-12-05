import SwiftUI

#if canImport(UIKit)
	import UIKit
#elseif canImport(AppKit)
	import AppKit
#endif

// -----------------------------------------------------------------------------
// 1. Dynamic Adaptive Color Builders
// -----------------------------------------------------------------------------

private func adaptiveColor(
	light: RGBAColorComponents,
	dark: RGBAColorComponents
) -> Color {
	#if canImport(UIKit)
		return Color(
			uiColor: UIColor { traitCollection in
				let selected = traitCollection.userInterfaceStyle == .dark ? dark : light
				return UIColor(
					red: CGFloat(selected.red),
					green: CGFloat(selected.green),
					blue: CGFloat(selected.blue),
					alpha: CGFloat(selected.alpha)
				)
			}
		)
	#elseif canImport(AppKit)
		return Color(
			nsColor: NSColor(name: nil) { appearance in
				let match = appearance.bestMatch(from: [.darkAqua, .aqua])
				let selected = match == .darkAqua ? dark : light
				return NSColor(
					red: CGFloat(selected.red),
					green: CGFloat(selected.green),
					blue: CGFloat(selected.blue),
					alpha: CGFloat(selected.alpha)
				)
			}
		)
	#else
		return Color(
			red: dark.red,
			green: dark.green,
			blue: dark.blue,
			opacity: dark.alpha
		)
	#endif
}

private func adaptiveToken(_ keyPath: KeyPath<AirShipColorPalette, RGBAColorComponents>) -> Color {
	adaptiveColor(
		light: AirShipColorPalette.light[keyPath: keyPath],
		dark: AirShipColorPalette.dark[keyPath: keyPath]
	)
}

// -----------------------------------------------------------------------------
// 2. AirShip Adaptive Theme Tokens
// -----------------------------------------------------------------------------

public enum AirShipTheme {
	public static let primaryBackground = adaptiveToken(\.primaryBackground)
	public static let primaryDarkBackground = primaryBackground
	public static let secondaryCardBackground = adaptiveToken(\.secondaryCardBackground)
	public static let accentCyan = adaptiveToken(\.accentCyan)
	public static let accentHeart = adaptiveToken(\.accentHeart)
	public static let textPrimary = adaptiveToken(\.textPrimary)
	public static let textSecondary = adaptiveToken(\.textSecondary)
	public static let onAccentForeground = adaptiveToken(\.onAccentForeground)
	public static let selectionHighlight = adaptiveColor(
		light: RGBAColorComponents(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.08),
		dark: RGBAColorComponents(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.16)
	)
	public static let pillCornerRadius: CGFloat = 28.0
	public static let cardCornerRadius: CGFloat = 16.0
}
