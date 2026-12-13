import AirShipDomain
import SwiftUI

public struct AirShipFeedbackCard: View {
	public let message: String
	public let color: Color
	public let autoDismissDelay: Duration
	public let onDismiss: (() -> Void)?

	public init(
		message: String,
		color: Color,
		autoDismissDelay: Duration = AirShipTheme.feedbackCardAutoDismissDelay,
		onDismiss: (() -> Void)? = nil
	) {
		self.message = message
		self.color = color
		self.autoDismissDelay = autoDismissDelay
		self.onDismiss = onDismiss
	}

	public var body: some View {
		HStack {
			Text(message)
				.font(.caption)
				.foregroundStyle(color)
			Spacer()
			if let onDismiss {
				Button(AirShipLocalization.string("Dismiss"), action: onDismiss)
					.font(.caption.weight(.semibold))
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		.task(id: message) {
			guard let onDismiss else { return }
			do {
				try await Task.sleep(for: autoDismissDelay)
			} catch {
				return
			}
			guard !Task.isCancelled else { return }
			onDismiss()
		}
	}
}
