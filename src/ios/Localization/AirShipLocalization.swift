import Foundation
import SwiftUI

public enum AirShipLocalization {
	public static var bundle: Bundle { .module }

	public static func resource(
		_ keyAndValue: String.LocalizationValue,
		comment: StaticString? = nil
	) -> LocalizedStringResource {
		LocalizedStringResource(
			keyAndValue,
			bundle: .atURL(bundle.bundleURL),
			comment: comment
		)
	}

	public static func resource(
		_ key: StaticString,
		defaultValue: String.LocalizationValue,
		comment: StaticString? = nil
	) -> LocalizedStringResource {
		LocalizedStringResource(
			key,
			defaultValue: defaultValue,
			bundle: .atURL(bundle.bundleURL),
			comment: comment
		)
	}

	public static func string(
		_ keyAndValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> String {
		var localizedResource = resource(keyAndValue, comment: comment)
		if let locale {
			localizedResource.locale = locale
		}

		return String(localized: localizedResource)
	}

	public static func string(
		_ key: StaticString,
		defaultValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> String {
		var localizedResource = resource(key, defaultValue: defaultValue, comment: comment)
		if let locale {
			localizedResource.locale = locale
		}

		return String(localized: localizedResource)
	}
}

extension Text {
	public init(
		airshipLocalized keyAndValue: String.LocalizationValue,
		comment: StaticString? = nil
	) {
		self.init(AirShipLocalization.resource(keyAndValue, comment: comment))
	}
}
