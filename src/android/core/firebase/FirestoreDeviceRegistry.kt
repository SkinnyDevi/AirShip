package com.airship.firebase

import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.designsystem.UiText
import com.airship.features.auth.DeviceRegistryResult
import com.skdvcsm.airship.R
import com.airship.features.auth.DeviceRegistrySyncing
import com.airship.features.auth.PeerDirectoryEntry
import com.airship.features.auth.PeerDirectoryLookingUp
import com.airship.features.auth.RegisteredDeviceRecord
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions
import kotlinx.coroutines.tasks.await

private object FirestoreRegistryCollections {
    const val Users = "users"
    const val Devices = "devices"
    const val PeerDirectory = "peerDirectory"
}

class FirestoreDeviceRegistry(
    private val firestore: FirebaseFirestore,
    private val networkGuard: FirebaseNetworkGuard = FirebaseNetworkGuard()
) : DeviceRegistrySyncing, PeerDirectoryLookingUp {

    override suspend fun registerDevice(
        uid: String,
        record: RegisteredDeviceRecord
    ): DeviceRegistryResult<Unit> = runCatching {
        val normalizedDeviceName = resolvedPeerDeviceName(record.deviceName)
        val normalizedAvatarEmoji = resolvedPeerAvatarEmoji(record.avatarEmoji)
        val devicePayload = mapOf(
            "userNameId" to record.userNameId,
            "deviceName" to normalizedDeviceName,
            "displayAlias" to record.displayAlias,
            "avatarEmoji" to normalizedAvatarEmoji,
            "fingerprintHex" to record.fingerprintHex,
            "publicKeyBase64" to record.publicKeyBase64,
            "platform" to record.platform,
            "ownerUid" to uid,
            "updatedAt" to FieldValue.serverTimestamp()
        )
        val directoryPayload = mapOf(
            "ownerUid" to uid,
            "userNameId" to record.userNameId,
            "displayAlias" to record.displayAlias,
            "deviceName" to normalizedDeviceName,
            "avatarEmoji" to normalizedAvatarEmoji,
            "fingerprintHex" to record.fingerprintHex,
            "updatedAt" to FieldValue.serverTimestamp()
        )

        networkGuard.runRequest {
            val batch = firestore.batch()
            batch.set(deviceDocument(uid, record.userNameId), devicePayload, SetOptions.merge())
            batch.set(peerDirectoryDocument(record.userNameId), directoryPayload, SetOptions.merge())
            batch.commit().await()
        }
        DeviceRegistryResult.Success(Unit)
    }.getOrElse { error ->
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to register device",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_register_device)
        )
        DeviceRegistryResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun unregisterDevice(
        uid: String,
        userNameId: String
    ): DeviceRegistryResult<Unit> = runCatching {
        networkGuard.runRequest {
            deviceDocument(uid, userNameId).delete().await()
        }
        deleteOwnedPeerDirectoryEntrySafely(uid, userNameId)
        DeviceRegistryResult.Success(Unit)
    }.getOrElse { error ->
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to unregister device",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_unregister_device)
        )
        DeviceRegistryResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun listDevices(uid: String): DeviceRegistryResult<List<RegisteredDeviceRecord>> =
        runCatching {
            val snapshot = networkGuard.runRequest {
                userDevicesCollection(uid).get().await()
            }
            val records = snapshot.documents.mapNotNull { doc ->
                val userNameId = doc.getString("userNameId") ?: doc.id
                val fingerprintHex = doc.getString("fingerprintHex") ?: return@mapNotNull null
                RegisteredDeviceRecord(
                    userNameId = userNameId,
                    deviceName = resolvedPeerDeviceName(doc.getString("deviceName")),
                    displayAlias = doc.getString("displayAlias").orEmpty(),
                    avatarEmoji = resolvedPeerAvatarEmoji(doc.getString("avatarEmoji")),
                    fingerprintHex = fingerprintHex,
                    publicKeyBase64 = doc.getString("publicKeyBase64").orEmpty(),
                    platform = doc.getString("platform") ?: "android",
                    ownerUid = doc.getString("ownerUid") ?: uid
                )
            }
            DeviceRegistryResult.Success(records)
        }.getOrElse { error ->
            val (message, uiText) = resolveFirebaseFailureMessage(
                error = error,
                fallbackMessage = "Failed to list devices",
                fallbackUiText = UiText.Resource(R.string.airship_failed_to_list_devices)
            )
            DeviceRegistryResult.Failure(message = message, uiText = uiText)
        }

    override suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit> =
        runCatching {
            val snapshot = networkGuard.runRequest {
                userDevicesCollection(uid).get().await()
            }
            if (snapshot.isEmpty) return DeviceRegistryResult.Success(Unit)
            val userNameIds = snapshot.documents.map { doc ->
                doc.getString("userNameId")?.takeIf { it.isNotBlank() } ?: doc.id
            }
            userNameIds.forEach { userNameId ->
                deleteOwnedPeerDirectoryEntrySafely(uid, userNameId)
            }
            networkGuard.runRequest {
                val batch = firestore.batch()
                snapshot.documents.forEach { doc -> batch.delete(doc.reference) }
                batch.commit().await()
            }
            DeviceRegistryResult.Success(Unit)
        }.getOrElse { error ->
            val (message, uiText) = resolveFirebaseFailureMessage(
                error = error,
                fallbackMessage = "Failed to delete account devices",
                fallbackUiText = UiText.Resource(R.string.airship_failed_to_delete_account_devices)
            )
            DeviceRegistryResult.Failure(message = message, uiText = uiText)
        }

    private suspend fun deleteOwnedPeerDirectoryEntrySafely(uid: String, userNameId: String) {
        runCatching {
            networkGuard.runRequest {
                val directoryDoc = peerDirectoryDocument(userNameId).get().await()
                if (directoryDoc.exists() && directoryDoc.getString("ownerUid") == uid) {
                    directoryDoc.reference.delete().await()
                }
            }
        }
    }

    override suspend fun lookupPeer(userNameId: String): DeviceRegistryResult<PeerDirectoryEntry?> =
        runCatching {
            val trimmed = userNameId.trim()
            if (trimmed.isEmpty()) return DeviceRegistryResult.Success(null)
            val entry = networkGuard.runRequest {
                val exactDoc = peerDirectoryDocument(trimmed).get().await()
                decodePeerDirectoryEntry(exactDoc)?.let { return@runRequest it }

                val uppercased = trimmed.uppercase()
                if (uppercased == trimmed) return@runRequest null
                val uppercasedDoc = peerDirectoryDocument(uppercased).get().await()
                decodePeerDirectoryEntry(uppercasedDoc)
            }
            DeviceRegistryResult.Success(entry)
        }.getOrElse { error ->
            val (message, uiText) = resolveFirebaseFailureMessage(
                error = error,
                fallbackMessage = "Failed to lookup peer",
                fallbackUiText = UiText.Resource(R.string.airship_failed_to_lookup_peer)
            )
            DeviceRegistryResult.Failure(message = message, uiText = uiText)
        }

    private fun decodePeerDirectoryEntry(doc: DocumentSnapshot): PeerDirectoryEntry? {
        if (!doc.exists()) return null
        val userNameId = doc.getString("userNameId")?.takeIf { it.isNotBlank() } ?: doc.id
        return PeerDirectoryEntry(
            ownerUid = doc.getString("ownerUid").orEmpty(),
            userNameId = userNameId,
            displayAlias = doc.getString("displayAlias")?.takeIf { it.isNotBlank() } ?: userNameId,
            deviceName = resolvedPeerDeviceName(doc.getString("deviceName")),
            avatarEmoji = resolvedPeerAvatarEmoji(doc.getString("avatarEmoji")),
            fingerprintHex = doc.getString("fingerprintHex").orEmpty()
        )
    }

    private fun userDocument(uid: String) = firestore
        .collection(FirestoreRegistryCollections.Users)
        .document(uid)

    private fun userDevicesCollection(uid: String) =
        userDocument(uid).collection(FirestoreRegistryCollections.Devices)

    private fun deviceDocument(uid: String, userNameId: String) =
        userDevicesCollection(uid).document(userNameId)

    private fun peerDirectoryDocument(userNameId: String) = firestore
        .collection(FirestoreRegistryCollections.PeerDirectory)
        .document(userNameId)
}
