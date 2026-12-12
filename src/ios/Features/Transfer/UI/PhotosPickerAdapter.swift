import AirShipDomain
import AirShipDesignSystem
import Foundation
import PhotosUI
import SwiftUI

public enum PhotosPickerAdapter {
	public static func loadAttachmentInputs(
		from pickerItems: [PhotosPickerItem]
	) async -> [Result<StagedAttachmentInput, Error>] {
		var results: [Result<StagedAttachmentInput, Error>] = []
		results.reserveCapacity(pickerItems.count)
		for pickerItem in pickerItems {
			results.append(await loadSinglePickerItem(pickerItem))
		}
		return results
	}

	private static func loadSinglePickerItem(
		_ pickerItem: PhotosPickerItem
	) async -> Result<StagedAttachmentInput, Error> {
		do {
			guard
				let importedPhoto = try await pickerItem.loadTransferable(
					type: ImportedPhotoTransferable.self
				)
			else {
				return .failure(AttachmentStagingError.photoLoadFailed("Unsupported media item"))
			}
			let input = StagedAttachmentInput(
				temporaryFileURL: importedPhoto.temporaryFileURL,
				sourceKind: .photoLibrary,
				fallbackContentType: pickerItem.supportedContentTypes.first,
				cleanupParentDirectory: true
			)
			return .success(input)
		} catch {
			return .failure(AttachmentStagingError.photoLoadFailed(error.localizedDescription))
		}
	}
}
