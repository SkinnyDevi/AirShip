import AirShipDomain

public enum UserSettingsDisplayCopy {
	public static var guestAliasSectionTitle: String {
		AirShipLocalization.string("Local Device Alias")
	}
	public static var signedInAliasSectionTitle: String {
		AirShipLocalization.string("Username")
	}
	public static var guestAliasSaveButtonTitle: String {
		AirShipLocalization.string("Save Device Alias")
	}
	public static var signedInAliasSaveButtonTitle: String {
		AirShipLocalization.string("Save Username")
	}
	public static var deviceNameSectionTitle: String {
		AirShipLocalization.string("Device Name")
	}
	public static var deviceNameSaveButtonTitle: String {
		AirShipLocalization.string("Save Device Name")
	}
	public static var deviceNameUpdatedMessage: String {
		AirShipLocalization.string("Device name updated")
	}
	public static var deviceNameFootnote: String {
		AirShipLocalization.string("Identifies this physical device on LAN (e.g., Felix's iPhone).")
	}
	public static var guestModeFootnote: String {
		AirShipLocalization.string(
			"Offline mode: your device alias and avatar emoji are stored locally for LAN discovery. Sign in to sync your profile and Trust List."
		)
	}
	public static var signedInModeFootnote: String {
		AirShipLocalization.string(
			"Synced with your AirShip cloud account and broadcast as your LAN device alias."
		)
	}
	public static var passwordResetSentMessage: String {
		AirShipLocalization.string("Password reset email sent. Check your inbox.")
	}
	public static var passwordUpdatedMessage: String {
		AirShipLocalization.string("Password updated.")
	}
	public static var signedOutMessage: String {
		AirShipLocalization.string("Signed out. Switched to offline guest mode.")
	}
	public static var cloudAccountDeletedMessage: String {
		AirShipLocalization.string("Account deleted.")
	}
}
