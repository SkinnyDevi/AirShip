package com.airship.firebase

import android.util.Log
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.designsystem.UiText
import com.airship.features.auth.TrustedContactRecord
import com.skdvcsm.airship.R
import com.airship.features.auth.TrustedContactsResult
import com.airship.features.auth.TrustedContactsSyncing
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await

private object FirestoreTrustedContactsCollections {
    const val Users = "users"
    const val TrustedContacts = "trustedContacts"
    const val MaxBatchDeleteCount = 450
}

private fun DocumentSnapshot.toTrustedContactRecord(): TrustedContactRecord? {
    val peerId = getString("peerIdentifier")?.takeIf { it.isNotBlank() } ?: id
    if (peerId.isBlank()) return null
    return TrustedContactRecord(
        peerIdentifier = peerId,
        displayAlias = getString("displayAlias")?.takeIf { it.isNotBlank() } ?: peerId,
        deviceName = resolvedPeerDeviceName(getString("deviceName")),
        avatarEmoji = resolvedPeerAvatarEmoji(getString("avatarEmoji")),
        fingerprintHex = getString("fingerprintHex").orEmpty(),
        isTrusted = getBoolean("isTrusted") ?: true,
        linkedUid = getString("linkedUid")
    )
}

class FirestoreTrustedContactsStore(
    private val firestore: FirebaseFirestore,
    private val networkGuard: FirebaseNetworkGuard = FirebaseNetworkGuard()
) : TrustedContactsSyncing {

    override fun observeTrustedContacts(uid: String): Flow<List<TrustedContactRecord>> = callbackFlow {
        val registration = trustedContactsCollection(uid).addSnapshotListener { snapshot, error ->
            if (error != null) {
                Log.e("AirShipFirestore", "observeTrustedContacts failed for uid=$uid", error)
                return@addSnapshotListener
            }
            if (snapshot == null) return@addSnapshotListener
            val contacts = snapshot.documents.mapNotNull { it.toTrustedContactRecord() }
            trySend(contacts)
        }
        awaitClose { registration.remove() }
    }

    override suspend fun upsertTrustedContact(
        uid: String,
        contact: TrustedContactRecord
    ): TrustedContactsResult<Unit> = runCatching {
        val normalized = contact.normalized()
        if (normalized.peerIdentifier.isEmpty()) {
            return TrustedContactsResult.Failure(
                message = "Peer identifier cannot be empty",
                uiText = UiText.Resource(R.string.airship_peer_identifier_cannot_be_empty)
            )
        }
        val payload = buildMap<String, Any> {
            put("peerIdentifier", normalized.peerIdentifier)
            put("displayAlias", normalized.displayAlias)
            put("deviceName", normalized.deviceName)
            put("avatarEmoji", normalized.avatarEmoji)
            put("fingerprintHex", normalized.fingerprintHex)
            put("isTrusted", normalized.isTrusted)
            put("updatedAt", FieldValue.serverTimestamp())
            normalized.linkedUid?.takeIf { it.isNotBlank() }?.let { put("linkedUid", it) }
        }
        networkGuard.runRequest {
            trustedContactDocument(uid, normalized.peerIdentifier)
                .set(payload, SetOptions.merge())
                .await()
        }
        TrustedContactsResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "upsertTrustedContact failed for uid=$uid peer=${contact.peerIdentifier}", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to save trusted contact",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_save_trusted_contact)
        )
        TrustedContactsResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun deleteTrustedContact(
        uid: String,
        peerIdentifier: String
    ): TrustedContactsResult<Unit> = runCatching {
        val trimmedId = peerIdentifier.trim()
        if (trimmedId.isEmpty()) return TrustedContactsResult.Success(Unit)
        networkGuard.runRequest {
            trustedContactDocument(uid, trimmedId).delete().await()
        }
        TrustedContactsResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "deleteTrustedContact failed for uid=$uid peer=$peerIdentifier", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to delete trusted contact",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_delete_trusted_contact)
        )
        TrustedContactsResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun deleteAllTrustedContacts(uid: String): TrustedContactsResult<Unit> =
        runCatching {
            val collection = trustedContactsCollection(uid)
            val documentIds = networkGuard.runRequest {
                collection.get().await().documents.map { it.id }
            }
            if (documentIds.isEmpty()) return TrustedContactsResult.Success(Unit)
            documentIds.chunked(FirestoreTrustedContactsCollections.MaxBatchDeleteCount).forEach { chunk ->
                networkGuard.runRequest {
                    val batch = firestore.batch()
                    chunk.forEach { docId -> batch.delete(collection.document(docId)) }
                    batch.commit().await()
                }
            }
            TrustedContactsResult.Success(Unit)
        }.getOrElse { error ->
            val (message, uiText) = resolveFirebaseFailureMessage(
                error = error,
                fallbackMessage = "Failed to clear trusted contacts",
                fallbackUiText = UiText.Resource(R.string.airship_failed_to_clear_trusted_contacts)
            )
            TrustedContactsResult.Failure(message = message, uiText = uiText)
        }

    private fun trustedContactsCollection(uid: String) = firestore
        .collection(FirestoreTrustedContactsCollections.Users)
        .document(uid)
        .collection(FirestoreTrustedContactsCollections.TrustedContacts)

    private fun trustedContactDocument(uid: String, peerIdentifier: String) =
        trustedContactsCollection(uid).document(peerIdentifier)
}
