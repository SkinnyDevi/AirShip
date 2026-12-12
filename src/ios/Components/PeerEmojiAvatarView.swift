import AirShipDomain
import CoreText
import SwiftUI

private enum PeerEmojiAvatarMetrics {
	static let emojiFontScale: CGFloat = 0.56
	static let borderLineWidth: CGFloat = 1.2
	static let backgroundFillOpacity: Double = 0.16
	static let borderStrokeOpacity: Double = 0.45
}

private func opticalHorizontalCenterOffset(for emoji: String, fontSize: CGFloat) -> CGFloat {
	guard !emoji.isEmpty, fontSize > 0 else { return 0 }
	let baseFont =
		CTFontCreateUIFontForLanguage(.system, fontSize, nil)
		?? CTFontCreateWithName("AppleColorEmoji" as CFString, fontSize, nil)
	let font = CTFontCreateForString(
		baseFont,
		emoji as CFString,
		CFRangeMake(0, emoji.utf16.count)
	)
	let attributes = [kCTFontAttributeName: font] as CFDictionary
	guard let attributedString = CFAttributedStringCreate(nil, emoji as CFString, attributes) else {
		return 0
	}
	let line = CTLineCreateWithAttributedString(attributedString)
	var ascent: CGFloat = 0
	var descent: CGFloat = 0
	var leading: CGFloat = 0
	let typographicWidth = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
	let imageBounds = CTLineGetImageBounds(line, nil)
	guard !imageBounds.isNull, typographicWidth > 0, imageBounds.width > 0 else {
		return 0
	}
	return (typographicWidth * 0.5) - imageBounds.midX
}

public struct PeerEmojiAvatarView: View {
	public let emoji: String
	public let diameter: CGFloat

	public init(emoji: String, diameter: CGFloat = 36) {
		self.emoji = resolvedPeerAvatarEmoji(emoji)
		self.diameter = diameter
	}

	public var body: some View {
		let fontSize = diameter * PeerEmojiAvatarMetrics.emojiFontScale
		let horizontalOffset = opticalHorizontalCenterOffset(for: emoji, fontSize: fontSize)

		ZStack {
			Circle()
				.fill(AirShipTheme.accentCyan.opacity(PeerEmojiAvatarMetrics.backgroundFillOpacity))
			Circle()
				.stroke(
					AirShipTheme.accentCyan.opacity(PeerEmojiAvatarMetrics.borderStrokeOpacity),
					lineWidth: PeerEmojiAvatarMetrics.borderLineWidth
				)
			Text(emoji)
				.font(.system(size: fontSize))
				.multilineTextAlignment(.center)
				.fixedSize()
				.offset(x: horizontalOffset)
		}
		.frame(width: diameter, height: diameter)
		.accessibilityHidden(true)
	}
}
