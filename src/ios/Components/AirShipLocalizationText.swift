import AirShipDomain
import SwiftUI

extension Text {
	public init(
		airshipLocalized keyAndValue: String.LocalizationValue,
		comment: StaticString? = nil
	) {
		self.init(verbatim: AirShipLocalization.string(keyAndValue, comment: comment))
	}
}
