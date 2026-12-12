import AirShipDomain
import Foundation

public protocol AppearancePreferencesWriting: Sendable {
	func saveAppearanceMode(_ mode: AppearanceMode)
}
