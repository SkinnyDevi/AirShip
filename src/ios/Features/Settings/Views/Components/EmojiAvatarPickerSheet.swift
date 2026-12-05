import SwiftUI

// -----------------------------------------------------------------------------
// 1. Grid Metrics
// -----------------------------------------------------------------------------

private enum EmojiPickerMetrics {
	static let gridColumnCount = 4
	static let gridSpacing: CGFloat = 12
	static let cellDiameter: CGFloat = 56
	static let cellEmojiFontSize: CGFloat = 28
	static let previewDiameter: CGFloat = 84
}

// -----------------------------------------------------------------------------
// 2. Emoji Avatar Picker Sheet
// -----------------------------------------------------------------------------

public struct EmojiAvatarPickerSheet: View {
	@Environment(\.dismiss) private var dismiss

	public let currentEmoji: String
	public let errorMessage: String?
	public let onSelectEmoji: @MainActor (String) async -> Bool

	@State private var customEmojiInput: String = ""
	@State private var isSubmitting: Bool = false

	public init(
		currentEmoji: String,
		errorMessage: String?,
		onSelectEmoji: @escaping @MainActor (String) async -> Bool
	) {
		self.currentEmoji = currentEmoji
		self.errorMessage = errorMessage
		self.onSelectEmoji = onSelectEmoji
	}

	public var body: some View {
		NavigationStack {
			ZStack {
				AirShipTheme.primaryDarkBackground.ignoresSafeArea()
				pickerScrollContent
			}
			.navigationTitle("Choose Profile Emoji")
			#if os(iOS)
				.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Close") { dismiss() }
						.foregroundStyle(AirShipTheme.accentCyan)
				}
			}
		}
	}

	private var pickerScrollContent: some View {
		ScrollView {
			VStack(spacing: 20) {
				ProfileEmojiAvatarView(
					emoji: currentEmoji,
					diameter: EmojiPickerMetrics.previewDiameter
				)
				curatedEmojiGridCard
				customEmojiInputCard
				if let errorMessage {
					feedbackBanner(errorMessage)
				}
			}
			.padding()
		}
	}

	private var curatedEmojiGridCard: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Presets")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)
			LazyVGrid(columns: gridColumns, spacing: EmojiPickerMetrics.gridSpacing) {
				ForEach(UserAccountDefaults.curatedAvatarEmojis, id: \.self, content: emojiCellButton)
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var gridColumns: [GridItem] {
		Array(
			repeating: GridItem(.flexible(), spacing: EmojiPickerMetrics.gridSpacing),
			count: EmojiPickerMetrics.gridColumnCount
		)
	}

	private func emojiCellButton(_ emoji: String) -> some View {
		let isSelected = emoji == currentEmoji
		return Button {
			submitEmojiSelection(emoji)
		} label: {
			Text(emoji)
				.font(.system(size: EmojiPickerMetrics.cellEmojiFontSize))
				.frame(
					width: EmojiPickerMetrics.cellDiameter,
					height: EmojiPickerMetrics.cellDiameter
				)
				.glassEffect(.regular.interactive(), in: .circle)
				.overlay {
					Circle()
						.stroke(
							isSelected ? AirShipTheme.accentCyan : Color.clear,
							lineWidth: 2
						)
				}
		}
		.buttonStyle(.plain)
		.disabled(isSubmitting)
	}

	private var customEmojiInputCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Custom Emoji")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)
			HStack(spacing: 12) {
				TextField("Paste or type 1 emoji", text: $customEmojiInput)
					.foregroundStyle(AirShipTheme.textPrimary)
					.padding(10)
					.glassEffect(.regular, in: .rect(cornerRadius: 12))
				applyCustomEmojiButton
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var applyCustomEmojiButton: some View {
		Button("Apply") {
			submitEmojiSelection(customEmojiInput)
		}
		.font(.subheadline.weight(.semibold))
		.foregroundStyle(AirShipTheme.primaryDarkBackground)
		.padding(.horizontal, 16)
		.padding(.vertical, 10)
		.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		.buttonStyle(.plain)
		.disabled(isSubmitting)
	}

	private func feedbackBanner(_ message: String) -> some View {
		Text(message)
			.font(.caption)
			.foregroundStyle(.red)
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 4)
	}

	private func submitEmojiSelection(_ emoji: String) {
		guard !isSubmitting else { return }
		isSubmitting = true
		Task {
			let didSucceed = await onSelectEmoji(emoji)
			isSubmitting = false
			if didSucceed {
				dismiss()
			}
		}
	}
}
