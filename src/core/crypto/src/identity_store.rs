use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use airship_domain::constants::DEFAULT_AVATAR_EMOJI;
use airship_primitives::cryptohash::encode_lowercase_hex;
use airship_primitives::errors::AirShipError;

use serde::{Deserialize, Serialize};

use crate::constants::ED25519_SECRET_KEY_LENGTH;
use crate::device_identity_store::DeviceIdentityStore;
use crate::generator::{
    Ed25519IdentityGenerator, IdentityKeyGenerator, identity_keypair_from_secret_bytes,
};
use crate::identity::{IdentityKeypair, PersistentDeviceIdentity};

const IDENTITY_FILE_NAME: &str = "identity.json";
const IDENTITY_TEMP_FILE_NAME: &str = "identity.json.tmp";

fn default_avatar_emoji() -> String {
    DEFAULT_AVATAR_EMOJI.to_string()
}

fn resolve_avatar_emoji(candidate_emoji: &str) -> String {
    let trimmed = candidate_emoji.trim();
    if trimmed.is_empty() {
        default_avatar_emoji()
    } else {
        trimmed.to_string()
    }
}

fn resolve_device_name(candidate_name: &str) -> String {
    candidate_name.trim().to_string()
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredIdentityRecord {
    secret_key_hex: String,
    display_alias: String,
    #[serde(default = "default_avatar_emoji")]
    avatar_emoji: String,
    #[serde(default)]
    device_name: String,
}

fn decode_hex_nibble(byte_char: u8) -> Result<u8, AirShipError> {
    match byte_char {
        b'0'..=b'9' => Ok(byte_char - b'0'),
        b'a'..=b'f' => Ok(byte_char - b'a' + 10),
        b'A'..=b'F' => Ok(byte_char - b'A' + 10),
        _ => Err(AirShipError::StorageFailure {
            message: "Stored secret key contains non-hex characters".to_string(),
        }),
    }
}

fn decode_secret_key_hex(
    secret_hex: &str,
) -> Result<[u8; ED25519_SECRET_KEY_LENGTH], AirShipError> {
    let expected_hex_length = ED25519_SECRET_KEY_LENGTH * 2;
    if secret_hex.len() != expected_hex_length {
        return Err(AirShipError::StorageFailure {
            message: format!("Invalid stored secret key length: {}", secret_hex.len()),
        });
    }

    let raw_chars = secret_hex.as_bytes();
    let mut secret_bytes = [0u8; ED25519_SECRET_KEY_LENGTH];
    for (index, byte_slot) in secret_bytes.iter_mut().enumerate() {
        let high = decode_hex_nibble(raw_chars[index * 2])?;
        let low = decode_hex_nibble(raw_chars[index * 2 + 1])?;
        *byte_slot = (high << 4) | low;
    }

    Ok(secret_bytes)
}

fn resolve_default_alias(candidate_alias: &str, user_name_id: &str) -> String {
    let trimmed = candidate_alias.trim();
    if !trimmed.is_empty() {
        return trimmed.to_string();
    }

    let suffix: String = user_name_id
        .chars()
        .rev()
        .take(4)
        .collect::<String>()
        .chars()
        .rev()
        .collect();
    format!("AirShip ({suffix})")
}

fn write_identity_atomically(
    storage_directory: &Path,
    record: &StoredIdentityRecord,
) -> Result<(), AirShipError> {
    fs::create_dir_all(storage_directory).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed creating identity storage directory: {error}"),
    })?;
    let serialized =
        serde_json::to_vec_pretty(record).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed serializing identity record: {error}"),
        })?;

    let temp_path = storage_directory.join(IDENTITY_TEMP_FILE_NAME);
    let final_path = storage_directory.join(IDENTITY_FILE_NAME);

    fs::write(&temp_path, serialized).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed writing temporary identity file: {error}"),
    })?;
    fs::rename(&temp_path, &final_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed committing identity file: {error}"),
    })
}

fn read_identity_record(
    identity_path: &Path,
) -> Result<Option<StoredIdentityRecord>, AirShipError> {
    if !identity_path.exists() {
        return Ok(None);
    }

    let raw_bytes = fs::read(identity_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed reading identity file: {error}"),
    })?;
    let parsed =
        serde_json::from_slice(&raw_bytes).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed parsing identity file: {error}"),
        })?;

    Ok(Some(parsed))
}

fn build_stored_record(
    keypair: &IdentityKeypair,
    display_alias: &str,
    avatar_emoji: &str,
    device_name: &str,
) -> StoredIdentityRecord {
    StoredIdentityRecord {
        secret_key_hex: encode_lowercase_hex(keypair.secret_key_bytes()),
        display_alias: display_alias.to_string(),
        avatar_emoji: resolve_avatar_emoji(avatar_emoji),
        device_name: resolve_device_name(device_name),
    }
}

fn build_persistent_identity(
    keypair: IdentityKeypair,
    display_alias: String,
    avatar_emoji: &str,
    device_name: &str,
) -> PersistentDeviceIdentity {
    PersistentDeviceIdentity::new(keypair, display_alias)
        .with_avatar_emoji(avatar_emoji)
        .with_device_name(device_name)
}

pub struct FileDeviceIdentityStore {
    storage_directory: PathBuf,
    operation_lock: Mutex<()>,
    key_generator: Ed25519IdentityGenerator,
}

impl FileDeviceIdentityStore {
    pub fn new(storage_directory: PathBuf) -> Self {
        Self {
            storage_directory,
            operation_lock: Mutex::new(()),
            key_generator: Ed25519IdentityGenerator::new(),
        }
    }

    fn identity_file_path(&self) -> PathBuf {
        self.storage_directory.join(IDENTITY_FILE_NAME)
    }

    fn load_or_create_unlocked(
        &self,
        default_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        if let Some(record) = read_identity_record(&self.identity_file_path())? {
            let secret_bytes = decode_secret_key_hex(&record.secret_key_hex)?;
            let keypair = identity_keypair_from_secret_bytes(secret_bytes)?;
            let resolved_alias =
                resolve_default_alias(&record.display_alias, keypair.derived_peer_id().as_str());
            let resolved_emoji = resolve_avatar_emoji(&record.avatar_emoji);
            let resolved_device_name = resolve_device_name(&record.device_name);
            return Ok(build_persistent_identity(
                keypair,
                resolved_alias,
                &resolved_emoji,
                &resolved_device_name,
            ));
        }

        let fresh_keypair = self
            .key_generator
            .generate_persistent_identity(default_alias)?;
        let resolved_alias =
            resolve_default_alias(default_alias, fresh_keypair.derived_peer_id().as_str());
        let resolved_emoji = default_avatar_emoji();
        let record = build_stored_record(&fresh_keypair, &resolved_alias, &resolved_emoji, "");

        write_identity_atomically(&self.storage_directory, &record)?;
        Ok(build_persistent_identity(
            fresh_keypair,
            resolved_alias,
            &resolved_emoji,
            "",
        ))
    }

    fn persist_identity_fields(
        &self,
        keypair: IdentityKeypair,
        display_alias: String,
        avatar_emoji: &str,
        device_name: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let updated_record =
            build_stored_record(&keypair, &display_alias, avatar_emoji, device_name);
        write_identity_atomically(&self.storage_directory, &updated_record)?;
        Ok(build_persistent_identity(
            keypair,
            display_alias,
            avatar_emoji,
            device_name,
        ))
    }
}

impl DeviceIdentityStore for FileDeviceIdentityStore {
    fn load_or_create_identity(
        &self,
        default_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let _guard = self
            .operation_lock
            .lock()
            .map_err(|_| AirShipError::StorageFailure {
                message: "Identity store lock poisoned".to_string(),
            })?;

        self.load_or_create_unlocked(default_alias)
    }

    fn update_display_alias(
        &self,
        updated_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let _guard = self
            .operation_lock
            .lock()
            .map_err(|_| AirShipError::StorageFailure {
                message: "Identity store lock poisoned".to_string(),
            })?;

        let current = self.load_or_create_unlocked(updated_alias)?;
        let trimmed = updated_alias.trim();
        if trimmed.is_empty() {
            return Ok(current);
        }

        self.persist_identity_fields(
            current.keypair().clone(),
            trimmed.to_string(),
            current.avatar_emoji(),
            current.device_name(),
        )
    }

    fn update_avatar_emoji(
        &self,
        updated_emoji: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let _guard = self
            .operation_lock
            .lock()
            .map_err(|_| AirShipError::StorageFailure {
                message: "Identity store lock poisoned".to_string(),
            })?;

        let current = self.load_or_create_unlocked("")?;
        let trimmed = updated_emoji.trim();
        if trimmed.is_empty() {
            return Ok(current);
        }

        self.persist_identity_fields(
            current.keypair().clone(),
            current.display_alias().to_string(),
            trimmed,
            current.device_name(),
        )
    }

    fn update_device_name(
        &self,
        updated_device_name: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let _guard = self
            .operation_lock
            .lock()
            .map_err(|_| AirShipError::StorageFailure {
                message: "Identity store lock poisoned".to_string(),
            })?;

        let current = self.load_or_create_unlocked("")?;
        let trimmed = updated_device_name.trim();
        if trimmed.is_empty() {
            return Ok(current);
        }

        self.persist_identity_fields(
            current.keypair().clone(),
            current.display_alias().to_string(),
            current.avatar_emoji(),
            trimmed,
        )
    }

    fn regenerate_identity(
        &self,
        default_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError> {
        let _guard = self
            .operation_lock
            .lock()
            .map_err(|_| AirShipError::StorageFailure {
                message: "Identity store lock poisoned".to_string(),
            })?;

        let existing_record = read_identity_record(&self.identity_file_path())?;
        let existing_alias = existing_record
            .as_ref()
            .map(|record| record.display_alias.clone())
            .unwrap_or_else(|| default_alias.to_string());
        let existing_device_name = existing_record
            .as_ref()
            .map(|record| resolve_device_name(&record.device_name))
            .unwrap_or_default();
        let fresh_keypair = self
            .key_generator
            .generate_persistent_identity(default_alias)?;
        let resolved_alias =
            resolve_default_alias(&existing_alias, fresh_keypair.derived_peer_id().as_str());
        let reset_emoji = default_avatar_emoji();

        self.persist_identity_fields(
            fresh_keypair,
            resolved_alias,
            &reset_emoji,
            &existing_device_name,
        )
    }
}
