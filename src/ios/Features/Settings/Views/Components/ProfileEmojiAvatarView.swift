import SwiftUI

// -----------------------------------------------------------------------------
// 1. Visual Metrics
// -----------------------------------------------------------------------------

private enum ProfileEmojiAvatarMetrics {
	static let emojiFontScale: CGFloat = 0.52
	static let borderLineWidth: CGFloat = 1.5
	static let editBadgeSize: CGFloat = 28
}

// -----------------------------------------------------------------------------
// 2. Profile Emoji Circle Component
// -----------------------------------------------------------------------------

public struct ProfileEmojiAvatarView: View {
	public let emoji: String
	public let diameter: CGFloat
	public let onTap: (() -> Void)?

	public init(
		emoji: String,
		diameter: CGFloat = 96,
		onTap: (() -> Void)? = nil
	) {
		self.emoji = emoji
		self.diameter = diameter
		self.onTap = onTap
	}

	public var body: some View {
		if let onTap {
			Button(action: onTap) {
				avatarCircleContent(showsEditBadge: true)
			}
			.buttonStyle(.plain)
			.accessibilityLabel("Change profile emoji")
		} else {
			avatarCircleContent(showsEditBadge: false)
		}
	}

	private func avatarCircleContent(showsEditBadge: Bool) -> some View {
		ZStack(alignment: .bottomTrailing) {
			emojiCircleSurface
			if showsEditBadge {
				editBadgeView
			}
		}
		.frame(width: diameter, height: diameter)
	}

	private var emojiCircleSurface: some View {
		Text(emoji)
			.font(.system(size: diameter * ProfileEmojiAvatarMetrics.emojiFontScale))
			.frame(width: diameter, height: diameter)
			.glassEffect(.regular.interactive(), in: .circle)
			.overlay {
				Circle()
					.stroke(
						AirShipTheme.accentCyan.opacity(0.45),
						lineWidth: ProfileEmojiAvatarMetrics.borderLineWidth
					)
			}
	}

	private var editBadgeView: some View {
		Image(systemName: "pencil")
			.font(.system(size: 12, weight: .bold))
			.foregroundStyle(AirShipTheme.primaryDarkBackground)
			.frame(
				width: ProfileEmojiAvatarMetrics.editBadgeSize,
				height: ProfileEmojiAvatarMetrics.editBadgeSize
			)
			.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .circle)
	}
}
