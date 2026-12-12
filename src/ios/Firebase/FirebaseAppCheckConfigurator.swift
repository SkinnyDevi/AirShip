@preconcurrency import FirebaseAppCheck
import FirebaseCore
import Foundation

final class AirShipAppAttestProviderFactory: NSObject, AppCheckProviderFactory {
	func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
		AppAttestProvider(app: app)
	}
}

public enum FirebaseAppCheckConfigurator {
	public static func configureAppCheckAndFirebase() {
		#if DEBUG
			let providerFactory: any AppCheckProviderFactory = AppCheckDebugProviderFactory()
		#else
			let providerFactory: any AppCheckProviderFactory = AirShipAppAttestProviderFactory()
		#endif

		AppCheck.setAppCheckProviderFactory(providerFactory)
		FirebaseApp.configure()
	}
}
