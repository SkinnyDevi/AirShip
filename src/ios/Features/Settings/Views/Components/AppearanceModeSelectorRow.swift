import SwiftUI

// -----------------------------------------------------------------------------
// 1. Visual Metrics
// -----------------------------------------------------------------------------

private enum AppearanceModeRowMetrics {
	static let horizontalPadding: CGFloat = 20
	static let verticalPadding: CGFloat = 16
	static let groupSpacing: CGFloat = 8
	static let buttonVerticalPadding: CGFloat = 10
	static let headerIconFontSize: CGFloat = 20
}

// -----------------------------------------------------------------------------
// 2. Three-Button Appearance Switcher Row (Auto / Light / Dark)
// -----------------------------------------------------------------------------

public struct AppearanceModeSelectorRow: View {
	@ObservedObject public var viewModel: AppearanceSettingsViewModel

	public init(viewModel: AppearanceSettingsViewModel) {
		self.viewModel = viewModel
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			headerRow
			modeButtonGroup
		}
		.padding(.horizontal, AppearanceModeRowMetrics.horizontalPadding)
		.padding(.vertical, AppearanceModeRowMetrics.verticalPadding)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var headerRow: some View {
		HStack {
			Text("Appearance")
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
			Spacer()
			Image(systemName: viewModel.selectedMode.systemIconName)
				.font(.system(size: AppearanceModeRowMetrics.headerIconFontSize, weight: .medium))
				.foregroundStyle(AirShipTheme.accentCyan)
		}
	}

	private var modeButtonGroup: some View {
		GlassEffectContainer(spacing: AppearanceModeRowMetrics.groupSpacing) {
			HStack(spacing: AppearanceModeRowMetrics.groupSpacing) {
				ForEach(AppearanceMode.allCases, content: modeButton)
			}
		}
	}

	private func modeButton(for mode: AppearanceMode) -> some View {
		let isSelected = viewModel.selectedMode == mode
		return Button {
			withAnimation(.bouncy) {
				viewModel.selectMode(mode)
			}
		} label: {
			modeButtonLabel(for: mode, isSelected: isSelected)
		}
		.buttonStyle(.plain)
	}

	private func modeButtonLabel(for mode: AppearanceMode, isSelected: Bool) -> some View {
		HStack(spacing: 6) {
			Image(systemName: mode.systemIconName)
				.font(.caption.weight(.semibold))
			Text(mode.title)
				.font(.subheadline.weight(isSelected ? .semibold : .medium))
		}
		.foregroundStyle(isSelected ? AirShipTheme.onAccentForeground : AirShipTheme.textPrimary)
		.frame(maxWidth: .infinity)
		.padding(.vertical, AppearanceModeRowMetrics.buttonVerticalPadding)
		.glassEffect(buttonGlassEffect(isSelected: isSelected), in: .capsule)
		.contentShape(Capsule())
	}

	private func buttonGlassEffect(isSelected: Bool) -> Glass {
		if isSelected {
			return .regular.tint(AirShipTheme.accentCyan).interactive()
		}
		return .regular.interactive()
	}
}
