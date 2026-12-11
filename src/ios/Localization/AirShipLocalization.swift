import Foundation
import SwiftUI

public enum AirShipLocalization {
	public static var bundle: Bundle { .module }

	public static func preferredLocale(
		preferredLanguages: [String] = Locale.preferredLanguages,
		mainBundleLocalizations: [String] = Bundle.main.localizations
	) -> Locale {
		let supportedMainLocalizations = mainBundleLocalizations.filter { $0 != "Base" }
		guard supportedMainLocalizations.count > 1 else {
			return Locale(identifier: "en")
		}

		let matched = Bundle.preferredLocalizations(
			from: bundle.localizations,
			forPreferences: preferredLanguages
		)
		
		return Locale(identifier: matched.first ?? "en")
	}

	public static func resource(
		_ keyAndValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> LocalizedStringResource {
		var localizedResource = LocalizedStringResource(
			keyAndValue,
			bundle: .atURL(bundle.bundleURL),
			comment: comment
		)
		localizedResource.locale = locale ?? preferredLocale()
		return localizedResource
	}

	public static func resource(
		_ key: StaticString,
		defaultValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> LocalizedStringResource {
		var localizedResource = LocalizedStringResource(
			key,
			defaultValue: defaultValue,
			bundle: .atURL(bundle.bundleURL),
			comment: comment
		)
		localizedResource.locale = locale ?? preferredLocale()
		return localizedResource
	}

	public static func string(
		_ keyAndValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> String {
		let localizedResource = resource(keyAndValue, locale: locale, comment: comment)
		return String(localized: localizedResource)
	}

	public static func string(
		_ key: StaticString,
		defaultValue: String.LocalizationValue,
		locale: Locale? = nil,
		comment: StaticString? = nil
	) -> String {
		let localizedResource = resource(
			key,
			defaultValue: defaultValue,
			locale: locale,
			comment: comment
		)
		return String(localized: localizedResource)
	}
}

extension Text {
	public init(
		airshipLocalized keyAndValue: String.LocalizationValue,
		comment: StaticString? = nil
	) {
		self.init(verbatim: AirShipLocalization.string(keyAndValue, comment: comment))
	}
}
