//! Cryptographic keypair generation, X.509 certificate pinning, and TLS 1.3 configurations.

pub mod constants;
pub mod device_identity_store;
pub mod generator;
pub mod identity;
pub mod identity_store;

// -----------------------------------------------------------------------------
// Unit Tests
// -----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use airship_domain::{constants::TrustLevel, peer_entity::PeerEntity};
    use airship_primitives::{
        bytebuffer::ByteBuffer, constants::ED25519_PUBLIC_KEY_LENGTH, errors::AirShipError,
    };

    use crate::device_identity_store::DeviceIdentityStore;
    use crate::generator::{
        CertificateValidator, Ed25519IdentityGenerator, IdentityKeyGenerator,
        MockCertificateValidator, MockIdentityKeyGenerator,
    };
    use crate::identity_store::FileDeviceIdentityStore;

    #[test]
    fn test_mock_key_generation() -> Result<(), AirShipError> {
        let identity_generator = MockIdentityKeyGenerator::new();
        let keypair = identity_generator.generate_persistent_identity("ALICE")?;
        assert_eq!(keypair.public_key_bytes().len(), ED25519_PUBLIC_KEY_LENGTH);
        assert_eq!(keypair.derived_peer_id().as_str(), "USER_ALICE");
        Ok(())
    }

    #[test]
    fn test_certificate_pin_matching() -> Result<(), AirShipError> {
        let identity_generator = MockIdentityKeyGenerator::new();
        let keypair = identity_generator.generate_persistent_identity("BOB")?;
        let peer = PeerEntity::new(
            keypair.derived_peer_id().clone(),
            "Bob Device".to_string(),
            keypair.public_fingerprint().clone(),
            TrustLevel::TrustedAutoDownload,
        );

        let validator = MockCertificateValidator::new();
        let dummy_cert = ByteBuffer::new(vec![0x30, 0x82, 0x01]);
        let is_valid = validator.validate_peer_certificate(&peer, &dummy_cert)?;
        assert!(is_valid);
        Ok(())
    }

    #[test]
    fn test_ed25519_generation_and_file_persistence() -> Result<(), AirShipError> {
        let generator = Ed25519IdentityGenerator::new();
        let first_key = generator.generate_persistent_identity("Ignored")?;
        assert_eq!(
            first_key.public_key_bytes().len(),
            ED25519_PUBLIC_KEY_LENGTH
        );
        assert!(first_key.derived_peer_id().as_str().starts_with("USER_"));
        assert_eq!(first_key.derived_peer_id().as_str().len(), 13);

        let temp_dir = std::env::temp_dir().join(format!(
            "airship_identity_store_test_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&temp_dir);

        let store = FileDeviceIdentityStore::new(temp_dir.clone());
        let created = store.load_or_create_identity("My iPhone")?;
        assert_eq!(created.display_alias(), "My iPhone");
        assert_eq!(created.device_name(), "");

        let with_device = store.update_device_name("  Felix's iPhone  ")?;
        assert_eq!(with_device.device_name(), "Felix's iPhone");
        assert_eq!(with_device.display_alias(), "My iPhone");

        let reloaded_store = FileDeviceIdentityStore::new(temp_dir.clone());
        let reloaded = reloaded_store.load_or_create_identity("Other Alias")?;
        assert_eq!(reloaded.user_name_id(), created.user_name_id());
        assert_eq!(reloaded.fingerprint_hex(), created.fingerprint_hex());
        assert_eq!(reloaded.display_alias(), "My iPhone");
        assert_eq!(reloaded.device_name(), "Felix's iPhone");

        let renamed = reloaded_store.update_display_alias("Work iPad")?;
        assert_eq!(renamed.display_alias(), "Work iPad");
        assert_eq!(renamed.avatar_emoji(), "😊");
        assert_eq!(renamed.device_name(), "Felix's iPhone");
        assert_eq!(renamed.user_name_id(), created.user_name_id());

        let with_emoji = reloaded_store.update_avatar_emoji("🚀")?;
        assert_eq!(with_emoji.avatar_emoji(), "🚀");
        assert_eq!(with_emoji.display_alias(), "Work iPad");
        assert_eq!(with_emoji.device_name(), "Felix's iPhone");

        let unchanged_empty = reloaded_store.update_device_name("   ")?;
        assert_eq!(unchanged_empty.device_name(), "Felix's iPhone");

        let regenerated = reloaded_store.regenerate_identity("Fallback")?;
        assert_eq!(regenerated.display_alias(), "Work iPad");
        assert_eq!(regenerated.avatar_emoji(), "😊");
        assert_eq!(regenerated.device_name(), "Felix's iPhone");
        assert_ne!(regenerated.fingerprint_hex(), created.fingerprint_hex());

        let _ = std::fs::remove_dir_all(&temp_dir);
        Ok(())
    }

    #[test]
    fn test_legacy_identity_json_without_device_name_migrates_cleanly() -> Result<(), AirShipError>
    {
        let temp_dir = std::env::temp_dir().join(format!(
            "airship_legacy_identity_test_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&temp_dir);
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");

        let legacy_json = format!(
            "{{\"secretKeyHex\":\"{}\",\"displayAlias\":\"Legacy Mac\",\"avatarEmoji\":\"🦊\"}}",
            "11".repeat(32)
        );
        std::fs::write(temp_dir.join("identity.json"), legacy_json).expect("write legacy identity");

        let store = FileDeviceIdentityStore::new(temp_dir.clone());
        let loaded = store.load_or_create_identity("Ignored")?;
        assert_eq!(loaded.display_alias(), "Legacy Mac");
        assert_eq!(loaded.avatar_emoji(), "🦊");
        assert_eq!(loaded.device_name(), "");

        let updated = store.update_device_name("MacBook Pro")?;
        assert_eq!(updated.device_name(), "MacBook Pro");
        assert_eq!(updated.avatar_emoji(), "🦊");

        let _ = std::fs::remove_dir_all(&temp_dir);
        Ok(())
    }
}
