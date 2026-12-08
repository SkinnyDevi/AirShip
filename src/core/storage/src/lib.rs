//! Embedded persistence interfaces and storage implementations for trusted peers and transfer logs.

pub mod constants;
pub mod file_storage_engine;
pub mod storage_engine;
pub mod store;

// -----------------------------------------------------------------------------
// Unit Tests
// -----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use airship_domain::{constants::TrustLevel, peer_entity::PeerEntity};
    use airship_primitives::{cryptohash::CryptoHash, errors::AirShipError, peer::PeerId};

    use crate::{
        constants::TransferRecord,
        file_storage_engine::FileStorageEngine,
        storage_engine::InMemoryStorageEngine,
        store::{TransferLogReadStore, TransferLogWriteStore, TrustReadStore, TrustWriteStore},
    };

    #[test]
    fn test_peer_crud_and_trust_toggle() -> Result<(), AirShipError> {
        let store = InMemoryStorageEngine::new();
        let peer_id = PeerId::new("USER_ALICE".to_string())?;
        let fingerprint = CryptoHash::from_hex("c".repeat(64))?;
        let peer = PeerEntity::new(
            peer_id.clone(),
            "Alice Phone".to_string(),
            fingerprint,
            TrustLevel::UntrustedPrompt,
        );

        store.save_peer(peer)?;
        let retrieved = store.find_peer_by_identifier(&peer_id)?;
        assert!(retrieved.is_some());
        assert_eq!(
            retrieved.map(|entity| entity.trust_level()),
            Some(TrustLevel::UntrustedPrompt)
        );

        store.update_trust_level(&peer_id, TrustLevel::TrustedAutoDownload)?;
        let updated = store.find_peer_by_identifier(&peer_id)?;
        assert_eq!(
            updated.map(|entity| entity.trust_level()),
            Some(TrustLevel::TrustedAutoDownload)
        );

        let deleted = store.delete_peer(&peer_id)?;
        assert!(deleted);
        assert!(store.find_peer_by_identifier(&peer_id)?.is_none());
        Ok(())
    }

    #[test]
    fn test_transfer_log_append_and_read() -> Result<(), AirShipError> {
        let store = InMemoryStorageEngine::new();
        let peer_id = PeerId::new("USER_BOB".to_string())?;
        let record = TransferRecord::new(
            "rec_1".to_string(),
            "pkg_1".to_string(),
            peer_id,
            1048576,
            true,
        );

        store.append_transfer_record(record)?;
        let records = store.list_transfer_records()?;
        assert_eq!(records.len(), 1);
        assert_eq!(
            records.first().map(|rec| rec.bytes_transferred()),
            Some(1048576)
        );
        Ok(())
    }

    #[test]
    fn test_file_storage_engine_persists_across_reload() -> Result<(), AirShipError> {
        let temp_dir =
            std::env::temp_dir().join(format!("airship_file_storage_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&temp_dir);

        let engine = FileStorageEngine::open(temp_dir.clone())?;
        let peer_alice = PeerEntity::new(
            PeerId::new("USER_ALICE".to_string())?,
            "Alice".to_string(),
            CryptoHash::from_hex("a".repeat(64))?,
            TrustLevel::UntrustedPrompt,
        )
        .with_avatar_emoji("🦊");
        let peer_bob = PeerEntity::new(
            PeerId::new("USER_BOB".to_string())?,
            "Bob".to_string(),
            CryptoHash::from_hex("b".repeat(64))?,
            TrustLevel::TrustedAutoDownload,
        );
        engine.save_peer(peer_bob)?;
        engine.save_peer(peer_alice)?;
        engine.update_trust_level(
            &PeerId::new("USER_ALICE".to_string())?,
            TrustLevel::TrustedAutoDownload,
        )?;
        engine.append_transfer_record(TransferRecord::new(
            "rec_1".to_string(),
            "pkg_1".to_string(),
            PeerId::new("USER_ALICE".to_string())?,
            2048,
            true,
        ))?;

        let reopened = FileStorageEngine::open(temp_dir.clone())?;
        let peers = reopened.list_all_peers()?;
        assert_eq!(peers.len(), 2);
        assert_eq!(peers[0].display_alias(), "Alice");
        assert_eq!(peers[0].avatar_emoji(), "🦊");
        assert!(peers[0].is_trusted());
        assert_eq!(reopened.list_transfer_records()?.len(), 1);

        assert!(reopened.delete_peer(&PeerId::new("USER_BOB".to_string())?)?);
        let reopened_again = FileStorageEngine::open(temp_dir.clone())?;
        assert_eq!(reopened_again.list_all_peers()?.len(), 1);

        let _ = std::fs::remove_dir_all(&temp_dir);
        Ok(())
    }
}
