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
    private val firestore: FirebaseFirestore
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
        trustedContactDocument(uid, normalized.peerIdentifier)
            .set(payload, SetOptions.merge())
            .await()
        TrustedContactsResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "upsertTrustedContact failed for uid=$uid peer=${contact.peerIdentifier}", error)
        TrustedContactsResult.Failure(
            message = error.localizedMessage ?: "Failed to save trusted contact",
            uiText = error.localizedMessage?.let(UiText::Plain) ?: UiText.Resource(R.string.airship_failed_to_save_trusted_contact)
        )
    }

    override suspend fun deleteTrustedContact(
        uid: String,
        peerIdentifier: String
    ): TrustedContactsResult<Unit> = runCatching {
        val trimmedId = peerIdentifier.trim()
        if (trimmedId.isEmpty()) return TrustedContactsResult.Success(Unit)
        trustedContactDocument(uid, trimmedId).delete().await()
        TrustedContactsResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "deleteTrustedContact failed for uid=$uid peer=$peerIdentifier", error)
        TrustedContactsResult.Failure(
            message = error.localizedMessage ?: "Failed to delete trusted contact",
            uiText = error.localizedMessage?.let(UiText::Plain) ?: UiText.Resource(R.string.airship_failed_to_delete_trusted_contact)
        )
    }

    override suspend fun deleteAllTrustedContacts(uid: String): TrustedContactsResult<Unit> =
        runCatching {
            val snapshot = trustedContactsCollection(uid).get().await()
            if (snapshot.isEmpty) return TrustedContactsResult.Success(Unit)
            val batch = firestore.batch()
            snapshot.documents.forEach { doc -> batch.delete(doc.reference) }
            batch.commit().await()
            TrustedContactsResult.Success(Unit)
        }.getOrElse { error ->
            TrustedContactsResult.Failure(
                message = error.localizedMessage ?: "Failed to clear trusted contacts",
                uiText = error.localizedMessage?.let(UiText::Plain) ?: UiText.Resource(R.string.airship_failed_to_clear_trusted_contacts)
            )
        }

    private fun trustedContactsCollection(uid: String) = firestore
        .collection(FirestoreTrustedContactsCollections.Users)
        .document(uid)
        .collection(FirestoreTrustedContactsCollections.TrustedContacts)

    private fun trustedContactDocument(uid: String, peerIdentifier: String) =
        trustedContactsCollection(uid).document(peerIdentifier)
}
