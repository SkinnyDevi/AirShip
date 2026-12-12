import AirShipDomain
import AirShipDesignSystem
import SwiftUI

private enum TrustListFilterMetrics {
	static let groupSpacing: CGFloat = 8
	static let pillIconSpacing: CGFloat = 6
	static let pillVerticalPadding: CGFloat = 9
}

public struct TrustListFilterBarView: View {
	@Binding public var selectedFilter: TrustListFilter

	public init(selectedFilter: Binding<TrustListFilter>) {
		self._selectedFilter = selectedFilter
	}

	public var body: some View {
		GlassEffectContainer(spacing: TrustListFilterMetrics.groupSpacing) {
			HStack(spacing: TrustListFilterMetrics.groupSpacing) {
				ForEach(TrustListFilter.allCases, content: filterPillButton)
			}
		}
		.padding(.horizontal)
	}

	private func filterPillButton(for filter: TrustListFilter) -> some View {
		let isSelected = selectedFilter == filter
		return Button {
			withAnimation(.bouncy) {
				selectedFilter = filter
			}
		} label: {
			filterPillLabel(for: filter, isSelected: isSelected)
		}
		.buttonStyle(.plain)
	}

	private func filterPillLabel(for filter: TrustListFilter, isSelected: Bool) -> some View {
		HStack(spacing: TrustListFilterMetrics.pillIconSpacing) {
			Image(systemName: filter.systemImageName)
				.font(.caption.weight(.semibold))
			Text(filter.title)
				.font(.subheadline.weight(isSelected ? .semibold : .medium))
		}
		.foregroundStyle(isSelected ? AirShipTheme.onAccentForeground : AirShipTheme.textPrimary)
		.frame(maxWidth: .infinity)
		.padding(.vertical, TrustListFilterMetrics.pillVerticalPadding)
		.glassEffect(pillGlassEffect(isSelected: isSelected), in: .capsule)
		.contentShape(Capsule())
	}

	private func pillGlassEffect(isSelected: Bool) -> Glass {
		if isSelected {
			return .regular.tint(AirShipTheme.accentCyan).interactive()
		}
		return .regular.interactive()
	}
}
