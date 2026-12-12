import AirShipDomain
import SwiftUI

private enum PeerEmojiAvatarMetrics {
	static let emojiFontScale: CGFloat = 0.56
	static let borderLineWidth: CGFloat = 1.2
	static let backgroundFillOpacity: Double = 0.16
	static let borderStrokeOpacity: Double = 0.45
}

public struct PeerEmojiAvatarView: View {
	public let emoji: String
	public let diameter: CGFloat

	public init(emoji: String, diameter: CGFloat = 36) {
		self.emoji = resolvedPeerAvatarEmoji(emoji)
		self.diameter = diameter
	}

	public var body: some View {
		Text(emoji)
			.font(.system(size: diameter * PeerEmojiAvatarMetrics.emojiFontScale))
			.frame(width: diameter, height: diameter)
			.background(
				AirShipTheme.accentCyan.opacity(PeerEmojiAvatarMetrics.backgroundFillOpacity),
				in: .circle
			)
			.overlay {
				Circle()
					.stroke(
						AirShipTheme.accentCyan.opacity(PeerEmojiAvatarMetrics.borderStrokeOpacity),
						lineWidth: PeerEmojiAvatarMetrics.borderLineWidth
					)
			}
			.accessibilityHidden(true)
	}
}
