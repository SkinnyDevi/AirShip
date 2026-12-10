package com.airship.firebase

import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.DeviceRegistrySyncing
import com.airship.features.auth.PeerDirectoryEntry
import com.airship.features.auth.PeerDirectoryLookingUp
import com.airship.features.auth.RegisteredDeviceRecord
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
    private val firestore: FirebaseFirestore
) : DeviceRegistrySyncing, PeerDirectoryLookingUp {

    override suspend fun registerDevice(
        uid: String,
        record: RegisteredDeviceRecord
    ): DeviceRegistryResult<Unit> = runCatching {
        val normalizedDeviceName = resolvedPeerDeviceName(record.deviceName)
        val devicePayload = mapOf(
            "userNameId" to record.userNameId,
            "deviceName" to normalizedDeviceName,
            "displayAlias" to record.displayAlias,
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
            "fingerprintHex" to record.fingerprintHex,
            "updatedAt" to FieldValue.serverTimestamp()
        )

        val batch = firestore.batch()
        batch.set(deviceDocument(uid, record.userNameId), devicePayload, SetOptions.merge())
        batch.set(peerDirectoryDocument(record.userNameId), directoryPayload, SetOptions.merge())
        batch.commit().await()
        DeviceRegistryResult.Success(Unit)
    }.getOrElse { error ->
        DeviceRegistryResult.Failure(error.localizedMessage ?: "Failed to register device")
    }

    override suspend fun unregisterDevice(
        uid: String,
        userNameId: String
    ): DeviceRegistryResult<Unit> = runCatching {
        val batch = firestore.batch()
        batch.delete(deviceDocument(uid, userNameId))
        batch.delete(peerDirectoryDocument(userNameId))
        batch.commit().await()
        DeviceRegistryResult.Success(Unit)
    }.getOrElse { error ->
        DeviceRegistryResult.Failure(error.localizedMessage ?: "Failed to unregister device")
    }

    override suspend fun listDevices(uid: String): DeviceRegistryResult<List<RegisteredDeviceRecord>> =
        runCatching {
            val snapshot = userDevicesCollection(uid).get().await()
            val records = snapshot.documents.mapNotNull { doc ->
                val userNameId = doc.getString("userNameId") ?: doc.id
                val fingerprintHex = doc.getString("fingerprintHex") ?: return@mapNotNull null
                RegisteredDeviceRecord(
                    userNameId = userNameId,
                    deviceName = resolvedPeerDeviceName(doc.getString("deviceName")),
                    displayAlias = doc.getString("displayAlias").orEmpty(),
                    fingerprintHex = fingerprintHex,
                    publicKeyBase64 = doc.getString("publicKeyBase64").orEmpty(),
                    platform = doc.getString("platform") ?: "android",
                    ownerUid = doc.getString("ownerUid") ?: uid
                )
            }
            DeviceRegistryResult.Success(records)
        }.getOrElse { error ->
            DeviceRegistryResult.Failure(error.localizedMessage ?: "Failed to list devices")
        }

    override suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit> =
        runCatching {
            val snapshot = userDevicesCollection(uid).get().await()
            if (snapshot.isEmpty) return DeviceRegistryResult.Success(Unit)
            val batch = firestore.batch()
            snapshot.documents.forEach { doc ->
                val userNameId = doc.getString("userNameId") ?: doc.id
                batch.delete(doc.reference)
                batch.delete(peerDirectoryDocument(userNameId))
            }
            batch.commit().await()
            DeviceRegistryResult.Success(Unit)
        }.getOrElse { error ->
            DeviceRegistryResult.Failure(error.localizedMessage ?: "Failed to delete account devices")
        }

    override suspend fun lookupPeer(userNameId: String): DeviceRegistryResult<PeerDirectoryEntry?> =
        runCatching {
            val trimmed = userNameId.trim()
            if (trimmed.isEmpty()) return DeviceRegistryResult.Success(null)
            val doc = peerDirectoryDocument(trimmed).get().await()
            if (!doc.exists()) return DeviceRegistryResult.Success(null)
            val entry = PeerDirectoryEntry(
                ownerUid = doc.getString("ownerUid").orEmpty(),
                userNameId = doc.getString("userNameId") ?: doc.id,
                displayAlias = doc.getString("displayAlias").orEmpty(),
                deviceName = resolvedPeerDeviceName(doc.getString("deviceName")),
                fingerprintHex = doc.getString("fingerprintHex").orEmpty()
            )
            DeviceRegistryResult.Success(entry)
        }.getOrElse { error ->
            DeviceRegistryResult.Failure(error.localizedMessage ?: "Failed to lookup peer")
        }

    private fun userDevicesCollection(uid: String) = firestore
        .collection(FirestoreRegistryCollections.Users)
        .document(uid)
        .collection(FirestoreRegistryCollections.Devices)

    private fun deviceDocument(uid: String, userNameId: String) =
        userDevicesCollection(uid).document(userNameId)

    private fun peerDirectoryDocument(userNameId: String) = firestore
        .collection(FirestoreRegistryCollections.PeerDirectory)
        .document(userNameId)
}
