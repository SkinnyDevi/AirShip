use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::RwLock;

use airship_domain::constants::{DEFAULT_AVATAR_EMOJI, TrustLevel};
use airship_domain::peer_entity::PeerEntity;
use airship_primitives::cryptohash::CryptoHash;
use airship_primitives::errors::AirShipError;
use airship_primitives::peer::PeerId;
use serde::{Deserialize, Serialize};

use crate::constants::TransferRecord;
use crate::store::{TransferLogReadStore, TransferLogWriteStore, TrustReadStore, TrustWriteStore};

const PEERS_FILE_NAME: &str = "peers.json";
const PEERS_TEMP_FILE_NAME: &str = "peers.json.tmp";
const TRANSFER_LOGS_FILE_NAME: &str = "transfer_logs.json";
const TRANSFER_LOGS_TEMP_FILE_NAME: &str = "transfer_logs.json.tmp";

fn default_avatar_emoji() -> String {
    DEFAULT_AVATAR_EMOJI.to_string()
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredPeerRecord {
    peer_identifier: String,
    display_alias: String,
    fingerprint_hex: String,
    is_trusted: bool,
    #[serde(default = "default_avatar_emoji")]
    avatar_emoji: String,
    #[serde(default)]
    device_name: String,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredTransferRecord {
    record_identifier: String,
    package_identifier: String,
    peer_identifier: String,
    bytes_transferred: u64,
    success: bool,
}

fn map_lock_error<T>(_: std::sync::PoisonError<T>) -> AirShipError {
    AirShipError::StorageFailure {
        message: "Storage lock poisoned".to_string(),
    }
}

fn peer_entity_to_record(entity: &PeerEntity) -> StoredPeerRecord {
    StoredPeerRecord {
        peer_identifier: entity.peer_identifier().as_str().to_string(),
        display_alias: entity.display_alias().to_string(),
        fingerprint_hex: entity.fingerprint().as_str().to_string(),
        is_trusted: entity.is_trusted(),
        avatar_emoji: entity.avatar_emoji().to_string(),
        device_name: entity.device_name().to_string(),
    }
}

fn record_to_peer_entity(record: StoredPeerRecord) -> Result<PeerEntity, AirShipError> {
    let peer_id = PeerId::new(record.peer_identifier)?;
    let fingerprint = CryptoHash::from_hex(record.fingerprint_hex)?;
    let trust_level = if record.is_trusted {
        TrustLevel::TrustedAutoDownload
    } else {
        TrustLevel::UntrustedPrompt
    };

    Ok(
        PeerEntity::new(peer_id, record.display_alias, fingerprint, trust_level)
            .with_avatar_emoji(record.avatar_emoji)
            .with_device_name(record.device_name),
    )
}

fn transfer_record_to_stored(record: &TransferRecord) -> StoredTransferRecord {
    StoredTransferRecord {
        record_identifier: record.record_identifier().to_string(),
        package_identifier: record.package_identifier().to_string(),
        peer_identifier: record.peer_identifier().as_str().to_string(),
        bytes_transferred: record.bytes_transferred(),
        success: record.is_success(),
    }
}

fn stored_to_transfer_record(record: StoredTransferRecord) -> Result<TransferRecord, AirShipError> {
    let peer_id = PeerId::new(record.peer_identifier)?;
    Ok(TransferRecord::new(
        record.record_identifier,
        record.package_identifier,
        peer_id,
        record.bytes_transferred,
        record.success,
    ))
}

fn write_json_atomically<T: Serialize>(
    directory: &Path,
    temp_name: &str,
    final_name: &str,
    payload: &T,
) -> Result<(), AirShipError> {
    let serialized =
        serde_json::to_vec_pretty(payload).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed serializing storage file {final_name}: {error}"),
        })?;
    let temp_path = directory.join(temp_name);
    let final_path = directory.join(final_name);

    fs::write(&temp_path, serialized).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed writing temporary file {temp_name}: {error}"),
    })?;
    fs::rename(&temp_path, &final_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed committing storage file {final_name}: {error}"),
    })
}

fn read_json_vec_or_empty<T: for<'de> Deserialize<'de>>(
    file_path: &Path,
) -> Result<Vec<T>, AirShipError> {
    if !file_path.exists() {
        return Ok(Vec::new());
    }

    let raw_bytes = fs::read(file_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed reading storage file: {error}"),
    })?;
    serde_json::from_slice(&raw_bytes).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed parsing storage file: {error}"),
    })
}

fn load_peers_map(storage_directory: &Path) -> Result<HashMap<PeerId, PeerEntity>, AirShipError> {
    let records: Vec<StoredPeerRecord> =
        read_json_vec_or_empty(&storage_directory.join(PEERS_FILE_NAME))?;
    let mut peers_map = HashMap::with_capacity(records.len());

    for record in records {
        let entity = record_to_peer_entity(record)?;
        peers_map.insert(entity.peer_identifier().clone(), entity);
    }

    Ok(peers_map)
}

fn load_transfer_logs(storage_directory: &Path) -> Result<Vec<TransferRecord>, AirShipError> {
    let records: Vec<StoredTransferRecord> =
        read_json_vec_or_empty(&storage_directory.join(TRANSFER_LOGS_FILE_NAME))?;
    let mut logs = Vec::with_capacity(records.len());

    for record in records {
        logs.push(stored_to_transfer_record(record)?);
    }

    Ok(logs)
}

pub struct FileStorageEngine {
    storage_directory: PathBuf,
    peer_storage: RwLock<HashMap<PeerId, PeerEntity>>,
    transfer_records: RwLock<Vec<TransferRecord>>,
}

impl FileStorageEngine {
    pub fn open(storage_directory: PathBuf) -> Result<Self, AirShipError> {
        fs::create_dir_all(&storage_directory).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed creating storage directory: {error}"),
        })?;
        let peers_map = load_peers_map(&storage_directory)?;
        let transfer_logs = load_transfer_logs(&storage_directory)?;

        Ok(Self {
            storage_directory,
            peer_storage: RwLock::new(peers_map),
            transfer_records: RwLock::new(transfer_logs),
        })
    }

    fn persist_peers(&self, peers_map: &HashMap<PeerId, PeerEntity>) -> Result<(), AirShipError> {
        let mut records: Vec<StoredPeerRecord> =
            peers_map.values().map(peer_entity_to_record).collect();
        records.sort_by(|left, right| {
            left.display_alias
                .to_lowercase()
                .cmp(&right.display_alias.to_lowercase())
        });

        write_json_atomically(
            &self.storage_directory,
            PEERS_TEMP_FILE_NAME,
            PEERS_FILE_NAME,
            &records,
        )
    }

    fn persist_transfer_logs(&self, logs: &[TransferRecord]) -> Result<(), AirShipError> {
        let records: Vec<StoredTransferRecord> =
            logs.iter().map(transfer_record_to_stored).collect();
        write_json_atomically(
            &self.storage_directory,
            TRANSFER_LOGS_TEMP_FILE_NAME,
            TRANSFER_LOGS_FILE_NAME,
            &records,
        )
    }
}

impl TrustReadStore for FileStorageEngine {
    fn find_peer_by_identifier(
        &self,
        peer_identifier: &PeerId,
    ) -> Result<Option<PeerEntity>, AirShipError> {
        let guard = self.peer_storage.read().map_err(map_lock_error)?;
        Ok(guard.get(peer_identifier).cloned())
    }

    fn find_peer_by_fingerprint(
        &self,
        fingerprint: &CryptoHash,
    ) -> Result<Option<PeerEntity>, AirShipError> {
        let guard = self.peer_storage.read().map_err(map_lock_error)?;
        let matched = guard
            .values()
            .find(|peer| peer.fingerprint() == fingerprint)
            .cloned();

        Ok(matched)
    }

    fn list_all_peers(&self) -> Result<Vec<PeerEntity>, AirShipError> {
        let guard = self.peer_storage.read().map_err(map_lock_error)?;
        let mut peers: Vec<PeerEntity> = guard.values().cloned().collect();
        peers.sort_by(|left, right| {
            left.display_alias()
                .to_lowercase()
                .cmp(&right.display_alias().to_lowercase())
        });

        Ok(peers)
    }
}

impl TrustWriteStore for FileStorageEngine {
    fn save_peer(&self, peer: PeerEntity) -> Result<(), AirShipError> {
        let mut guard = self.peer_storage.write().map_err(map_lock_error)?;
        guard.insert(peer.peer_identifier().clone(), peer);
        self.persist_peers(&guard)
    }

    fn update_trust_level(
        &self,
        peer_identifier: &PeerId,
        new_level: TrustLevel,
    ) -> Result<(), AirShipError> {
        let mut guard = self.peer_storage.write().map_err(map_lock_error)?;
        let existing = guard
            .get(peer_identifier)
            .ok_or_else(|| AirShipError::PeerNotFound {
                peer_identifier: peer_identifier.as_str().to_string(),
            })?;
        let updated = PeerEntity::new(
            existing.peer_identifier().clone(),
            existing.display_alias().to_string(),
            existing.fingerprint().clone(),
            new_level,
        )
        .with_avatar_emoji(existing.avatar_emoji())
        .with_device_name(existing.device_name());

        guard.insert(peer_identifier.clone(), updated);
        self.persist_peers(&guard)
    }

    fn delete_peer(&self, peer_identifier: &PeerId) -> Result<bool, AirShipError> {
        let mut guard = self.peer_storage.write().map_err(map_lock_error)?;
        let was_removed = guard.remove(peer_identifier).is_some();
        if was_removed {
            self.persist_peers(&guard)?;
        }

        Ok(was_removed)
    }
}

impl TransferLogReadStore for FileStorageEngine {
    fn list_transfer_records(&self) -> Result<Vec<TransferRecord>, AirShipError> {
        let guard = self.transfer_records.read().map_err(map_lock_error)?;
        Ok(guard.clone())
    }
}

impl TransferLogWriteStore for FileStorageEngine {
    fn append_transfer_record(&self, record: TransferRecord) -> Result<(), AirShipError> {
        let mut guard = self.transfer_records.write().map_err(map_lock_error)?;
        guard.push(record);
        self.persist_transfer_logs(&guard)
    }
}
