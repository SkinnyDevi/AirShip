import AirShipDomain
import AirShipDesignSystem
import SwiftUI

private enum SocialIdBannerMetrics {
	static let horizontalPadding: CGFloat = 14
	static let verticalPadding: CGFloat = 10
	static let copyButtonHorizontalPadding: CGFloat = 12
	static let copyButtonVerticalPadding: CGFloat = 7
}

public struct SocialIdBannerView: View {
	public let socialId: String
	public let isCopied: Bool
	public let onCopy: () -> Void

	public init(
		socialId: String,
		isCopied: Bool,
		onCopy: @escaping () -> Void
	) {
		self.socialId = socialId
		self.isCopied = isCopied
		self.onCopy = onCopy
	}

	public var body: some View {
		HStack(spacing: 12) {
			socialIdLabels
			Spacer(minLength: 8)
			copyButton
		}
		.padding(.horizontal, SocialIdBannerMetrics.horizontalPadding)
		.padding(.vertical, SocialIdBannerMetrics.verticalPadding)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		.padding(.horizontal)
	}

	private var socialIdLabels: some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(airshipLocalized: "Your Social ID")
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)

			Text(socialId)
				.font(.subheadline.weight(.semibold).monospaced())
				.foregroundStyle(AirShipTheme.textPrimary)
				.lineLimit(1)
				.truncationMode(.middle)
				.textSelection(.enabled)
		}
	}

	private var copyButton: some View {
		Button(action: onCopy) {
			Label(
				isCopied
					? AirShipLocalization.string("Copied")
					: AirShipLocalization.string("Copy"),
				systemImage: isCopied ? "checkmark" : "doc.on.doc"
			)
			.font(.caption.weight(.semibold))
			.foregroundStyle(AirShipTheme.onAccentForeground)
			.padding(.horizontal, SocialIdBannerMetrics.copyButtonHorizontalPadding)
			.padding(.vertical, SocialIdBannerMetrics.copyButtonVerticalPadding)
			.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(
			isCopied
				? AirShipLocalization.string("Social ID copied")
				: AirShipLocalization.string("Copy Social ID")
		)
	}
}
