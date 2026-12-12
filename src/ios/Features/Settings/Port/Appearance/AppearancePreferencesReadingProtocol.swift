import AirShipDomain
import Foundation

public protocol AppearancePreferencesReading: Sendable {
	func loadAppearanceMode() -> AppearanceMode
}
