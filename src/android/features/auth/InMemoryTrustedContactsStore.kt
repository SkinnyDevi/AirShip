package com.airship.features.auth

import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update

class InMemoryTrustedContactsStore : TrustedContactsSyncing {
    private val contactsByUidFlow =
        MutableStateFlow<Map<String, Map<String, TrustedContactRecord>>>(emptyMap())

    override fun observeTrustedContacts(uid: String): Flow<List<TrustedContactRecord>> =
        contactsByUidFlow.map { allByUid ->
            allByUid[uid]?.values?.sortedBy { it.displayAlias.lowercase() }.orEmpty()
        }

    override suspend fun upsertTrustedContact(
        uid: String,
        contact: TrustedContactRecord
    ): TrustedContactsResult<Unit> {
        val normalized = contact.normalized()
        if (normalized.peerIdentifier.isEmpty()) {
            return TrustedContactsResult.Failure(
                message = "Peer identifier cannot be empty",
                uiText = UiText.Resource(R.string.airship_peer_identifier_cannot_be_empty)
            )
        }
        contactsByUidFlow.update { current ->
            val updatedUserMap = current[uid].orEmpty() + (normalized.peerIdentifier to normalized)
            current + (uid to updatedUserMap)
        }
        return TrustedContactsResult.Success(Unit)
    }

    override suspend fun deleteTrustedContact(
        uid: String,
        peerIdentifier: String
    ): TrustedContactsResult<Unit> {
        val trimmedId = peerIdentifier.trim()
        contactsByUidFlow.update { current ->
            val updatedUserMap = current[uid].orEmpty() - trimmedId
            current + (uid to updatedUserMap)
        }
        return TrustedContactsResult.Success(Unit)
    }

    override suspend fun deleteAllTrustedContacts(uid: String): TrustedContactsResult<Unit> {
        contactsByUidFlow.update { current -> current - uid }
        return TrustedContactsResult.Success(Unit)
    }
}
