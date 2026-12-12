import AirShipDomain
import AirShipDesignSystem
import SwiftUI

extension AppearanceMode {
	public var preferredColorScheme: ColorScheme? {
		switch self {
		case .auto:
			return nil
		case .light:
			return .light
		case .dark:
			return .dark
		}
	}
}
