import AirShipDomain
import Foundation

private let simulatorArchitectures: Set<String> = ["arm64", "x86_64", "i386"]
private let genericFallbackDeviceNames: Set<String> = ["iPhone", "iPad", "Mac"]

private let appleDeviceMarketingNames: [String: String] = [
	// iPhone
	"iPhone10,1": "iPhone 8",
	"iPhone10,4": "iPhone 8",
	"iPhone10,2": "iPhone 8 Plus",
	"iPhone10,5": "iPhone 8 Plus",
	"iPhone10,3": "iPhone X",
	"iPhone10,6": "iPhone X",
	"iPhone11,2": "iPhone XS",
	"iPhone11,4": "iPhone XS Max",
	"iPhone11,6": "iPhone XS Max",
	"iPhone11,8": "iPhone XR",
	"iPhone12,1": "iPhone 11",
	"iPhone12,3": "iPhone 11 Pro",
	"iPhone12,5": "iPhone 11 Pro Max",
	"iPhone12,8": "iPhone SE (2nd gen)",
	"iPhone13,1": "iPhone 12 mini",
	"iPhone13,2": "iPhone 12",
	"iPhone13,3": "iPhone 12 Pro",
	"iPhone13,4": "iPhone 12 Pro Max",
	"iPhone14,2": "iPhone 13 Pro",
	"iPhone14,3": "iPhone 13 Pro Max",
	"iPhone14,4": "iPhone 13 mini",
	"iPhone14,5": "iPhone 13",
	"iPhone14,6": "iPhone SE (3rd gen)",
	"iPhone14,7": "iPhone 14",
	"iPhone14,8": "iPhone 14 Plus",
	"iPhone15,2": "iPhone 14 Pro",
	"iPhone15,3": "iPhone 14 Pro Max",
	"iPhone15,4": "iPhone 15",
	"iPhone15,5": "iPhone 15 Plus",
	"iPhone16,1": "iPhone 15 Pro",
	"iPhone16,2": "iPhone 15 Pro Max",
	"iPhone17,1": "iPhone 16 Pro",
	"iPhone17,2": "iPhone 16 Pro Max",
	"iPhone17,3": "iPhone 16",
	"iPhone17,4": "iPhone 16 Plus",
	"iPhone17,5": "iPhone 16e",
	"iPhone18,1": "iPhone 17 Pro",
	"iPhone18,2": "iPhone 17 Pro Max",
	"iPhone18,3": "iPhone 17",
	"iPhone18,4": "iPhone Air",
	"iPhone19,1": "iPhone 18",
	"iPhone19,2": "iPhone 18 Pro",
	"iPhone19,3": "iPhone 18 Pro Max",
	// iPad
	"iPad7,11": "iPad (7th gen)",
	"iPad7,12": "iPad (7th gen)",
	"iPad11,1": "iPad mini (5th gen)",
	"iPad11,2": "iPad mini (5th gen)",
	"iPad11,3": "iPad Air (3rd gen)",
	"iPad11,4": "iPad Air (3rd gen)",
	"iPad11,6": "iPad (8th gen)",
	"iPad11,7": "iPad (8th gen)",
	"iPad12,1": "iPad (9th gen)",
	"iPad12,2": "iPad (9th gen)",
	"iPad13,1": "iPad Air (4th gen)",
	"iPad13,2": "iPad Air (4th gen)",
	"iPad13,4": "iPad Pro 11-inch (3rd gen)",
	"iPad13,5": "iPad Pro 11-inch (3rd gen)",
	"iPad13,6": "iPad Pro 11-inch (3rd gen)",
	"iPad13,7": "iPad Pro 11-inch (3rd gen)",
	"iPad13,8": "iPad Pro 12.9-inch (5th gen)",
	"iPad13,9": "iPad Pro 12.9-inch (5th gen)",
	"iPad13,10": "iPad Pro 12.9-inch (5th gen)",
	"iPad13,11": "iPad Pro 12.9-inch (5th gen)",
	"iPad13,16": "iPad Air (5th gen)",
	"iPad13,17": "iPad Air (5th gen)",
	"iPad13,18": "iPad (10th gen)",
	"iPad13,19": "iPad (10th gen)",
	"iPad14,1": "iPad mini (6th gen)",
	"iPad14,2": "iPad mini (6th gen)",
	"iPad14,3": "iPad Pro 11-inch (4th gen)",
	"iPad14,4": "iPad Pro 11-inch (4th gen)",
	"iPad14,5": "iPad Pro 12.9-inch (6th gen)",
	"iPad14,6": "iPad Pro 12.9-inch (6th gen)",
	"iPad14,8": "iPad Air 11-inch (M2)",
	"iPad14,9": "iPad Air 11-inch (M2)",
	"iPad14,10": "iPad Air 13-inch (M2)",
	"iPad14,11": "iPad Air 13-inch (M2)",
	"iPad15,3": "iPad Air 11-inch (M3)",
	"iPad15,4": "iPad Air 11-inch (M3)",
	"iPad15,5": "iPad Air 13-inch (M3)",
	"iPad15,6": "iPad Air 13-inch (M3)",
	"iPad16,1": "iPad mini (A17 Pro)",
	"iPad16,2": "iPad mini (A17 Pro)",
	"iPad16,3": "iPad Pro 11-inch (M4)",
	"iPad16,4": "iPad Pro 11-inch (M4)",
	"iPad16,5": "iPad Pro 13-inch (M4)",
	"iPad16,6": "iPad Pro 13-inch (M4)",
	"iPad17,1": "iPad Pro 11-inch (M5)",
	"iPad17,2": "iPad Pro 11-inch (M5)",
	"iPad17,3": "iPad Pro 13-inch (M5)",
	"iPad17,4": "iPad Pro 13-inch (M5)",
]

private func nonEmptyTrimmed(_ rawValue: String?) -> String? {
	guard let rawValue else { return nil }
	let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty ? nil : trimmed
}

public func isGenericFallbackDeviceName(_ deviceName: String) -> Bool {
	let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty || genericFallbackDeviceNames.contains(trimmed)
}

public func appleDeviceMarketingName(forModelIdentifier identifier: String) -> String? {
	guard let trimmed = nonEmptyTrimmed(identifier) else {
		return nil
	}

	return appleDeviceMarketingNames[trimmed]
}

public func resolveAppleDeviceDisplayName(
	hardwareIdentifier: String,
	simulatorModelIdentifier: String?,
	simulatorDeviceName: String?,
	fallbackModel: String
) -> String {
	let resolvedFallback = nonEmptyTrimmed(fallbackModel) ?? "iPhone"
	let trimmedHardware = nonEmptyTrimmed(hardwareIdentifier) ?? ""

	if simulatorArchitectures.contains(trimmedHardware) {
		if let simModelId = simulatorModelIdentifier,
			let mappedSimName = appleDeviceMarketingName(forModelIdentifier: simModelId)
		{
			return mappedSimName
		}

		return nonEmptyTrimmed(simulatorDeviceName) ?? resolvedFallback
	}

	return appleDeviceMarketingName(forModelIdentifier: trimmedHardware) ?? resolvedFallback
}

public func currentHardwareMachineIdentifier() -> String {
	var systemInfo = utsname()
	uname(&systemInfo)
	return withUnsafePointer(to: &systemInfo.machine) { machinePtr in
		machinePtr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { cStringPtr in
			String(cString: cStringPtr)
		}
	}
}
