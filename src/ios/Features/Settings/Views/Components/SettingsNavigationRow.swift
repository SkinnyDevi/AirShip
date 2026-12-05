import SwiftUI

// -----------------------------------------------------------------------------
// 1. Icon Specification
// -----------------------------------------------------------------------------

public enum SettingsRowIconKind: Equatable, Sendable {
	case systemSymbol(String)
	case personWithGear
}

private enum SettingsNavigationRowMetrics {
	static let horizontalPadding: CGFloat = 20
	static let verticalPadding: CGFloat = 18
	static let iconFontSize: CGFloat = 22
}

// -----------------------------------------------------------------------------
// 2. Reusable Settings Pill Row Component
// -----------------------------------------------------------------------------

public struct SettingsNavigationRow: View {
	public let title: String
	public let subtitle: String?
	public let iconKind: SettingsRowIconKind

	public init(
		title: String,
		subtitle: String? = nil,
		iconKind: SettingsRowIconKind
	) {
		self.title = title
		self.subtitle = subtitle
		self.iconKind = iconKind
	}

	public var body: some View {
		HStack(spacing: 12) {
			titleStack
			Spacer()
			trailingIconView
		}
		.padding(.horizontal, SettingsNavigationRowMetrics.horizontalPadding)
		.padding(.vertical, SettingsNavigationRowMetrics.verticalPadding)
		.frame(maxWidth: .infinity, alignment: .leading)
		.glassEffect(.regular.interactive(), in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		.contentShape(RoundedRectangle(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var titleStack: some View {
		VStack(alignment: .leading, spacing: 3) {
			Text(title)
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
			if let subtitle, !subtitle.isEmpty {
				Text(subtitle)
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		}
	}

	@ViewBuilder
	private var trailingIconView: some View {
		switch iconKind {
		case .systemSymbol(let symbolName):
			Image(systemName: symbolName)
				.font(.system(size: SettingsNavigationRowMetrics.iconFontSize, weight: .medium))
				.foregroundStyle(AirShipTheme.accentCyan)
		case .personWithGear:
			personWithGearIcon
		}
	}

	private var personWithGearIcon: some View {
		ZStack(alignment: .bottomTrailing) {
			Image(systemName: "person")
				.font(.system(size: SettingsNavigationRowMetrics.iconFontSize, weight: .medium))
			Image(systemName: "gearshape.fill")
				.font(.system(size: 11, weight: .bold))
				.offset(x: 5, y: 3)
		}
		.foregroundStyle(AirShipTheme.accentCyan)
		.padding(.trailing, 4)
	}
}
