import Foundation

public enum TrustListFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
	case all
	case trusted
	case nearby

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .all:
			return "All"
		case .trusted:
			return "Trusted"
		case .nearby:
			return "Nearby"
		}
	}

	public var systemImageName: String {
		switch self {
		case .all:
			return "person.2.fill"
		case .trusted:
			return "heart.fill"
		case .nearby:
			return "wifi"
		}
	}
}
