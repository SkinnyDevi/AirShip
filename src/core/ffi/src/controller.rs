use std::net::{IpAddr, SocketAddr, ToSocketAddrs};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use airship_crypto::device_identity_store::DeviceIdentityStore;
use airship_crypto::identity::PersistentDeviceIdentity;
use airship_crypto::identity_store::FileDeviceIdentityStore;
use airship_domain::constants::{HTTP_STATUS_ACCEPTED_PENDING, HTTP_STATUS_OK, TrustLevel};
use airship_domain::peer_entity::PeerEntity;
use airship_network::network_interfaces::PackageReceiver;
use airship_network::tcp_receiver::TcpPackageReceiver;
use airship_network::tcp_transfer::TcpTransferClient;
use airship_network::transfer_models::{
    DownloadedItemOutcome, IncomingEventListener, IncomingPackageEvent, IncomingTrustPolicy,
    OutgoingPayloadSource, OutgoingTransferItem, PayloadByteStream, PayloadByteStreamProvider,
    TransferProgressListener, TransferProgressPhase, TransferSenderIdentity,
};
use airship_network::wire_messages::WirePackageManifest;
use airship_primitives::cryptohash::CryptoHash;
use airship_primitives::errors::AirShipError;
use airship_primitives::peer::PeerId;
use airship_storage::file_storage_engine::FileStorageEngine;
use airship_storage::store::{TrustReadStore, TrustWriteStore};

use crate::data_models::{
    FfiAirShipError, FfiDownloadedItemResult, FfiIncomingEventCallback, FfiIncomingPackageEvent,
    FfiIncomingPackageItem, FfiIncomingPackageOffer, FfiLocalIdentity, FfiOutgoingPayloadSource,
    FfiOutgoingTransferItem, FfiPayloadByteStream, FfiPayloadByteStreamProvider, FfiPeerInfo,
    FfiTransferDecision, FfiTransferProgressCallback, FfiTransferProgressPhase,
};

struct ProgressCallbackAdapter {
    callback: Box<dyn FfiTransferProgressCallback>,
}

impl TransferProgressListener for ProgressCallbackAdapter {
    fn on_progress(&self, phase: TransferProgressPhase) {
        self.callback.on_progress(map_progress_phase(phase));
    }
}

struct IncomingEventCallbackAdapter {
    callback: Box<dyn FfiIncomingEventCallback>,
}

impl IncomingEventListener for IncomingEventCallbackAdapter {
    fn on_event(&self, event: IncomingPackageEvent) {
        self.callback.on_event(map_incoming_event(event));
    }
}

fn map_ffi_error_to_core(error: FfiAirShipError) -> AirShipError {
    match error {
        FfiAirShipError::TransferCancelled => AirShipError::TransferCancelled,
        FfiAirShipError::TransferRejected { reason } => AirShipError::TransferRejected { reason },
        FfiAirShipError::ChecksumMismatch { item_name } => {
            AirShipError::ChecksumMismatch { item_name }
        }
        FfiAirShipError::EmptyPayload => AirShipError::EmptyPayload,
        FfiAirShipError::InvalidPayload { detail } => {
            AirShipError::InvalidPayload { message: detail }
        }
        FfiAirShipError::NetworkUnavailable { detail } => {
            AirShipError::NetworkFailure { message: detail }
        }
        FfiAirShipError::InitializationFailed { detail } => {
            AirShipError::StorageFailure { message: detail }
        }
        FfiAirShipError::PeerNotFound { peer_identifier } => {
            AirShipError::PeerNotFound { peer_identifier }
        }
        FfiAirShipError::TransferFailed { detail } => {
            AirShipError::TransferFailed { message: detail }
        }
    }
}

struct FfiByteStreamAdapter {
    stream: Arc<dyn FfiPayloadByteStream>,
}

impl PayloadByteStream for FfiByteStreamAdapter {
    fn read_chunk(&mut self, max_bytes: usize) -> Result<Vec<u8>, AirShipError> {
        self.stream
            .read_chunk(max_bytes as u64)
            .map_err(map_ffi_error_to_core)
    }
}

struct FfiByteStreamProviderAdapter {
    provider: Arc<dyn FfiPayloadByteStreamProvider>,
}

impl PayloadByteStreamProvider for FfiByteStreamProviderAdapter {
    fn open_stream(&self) -> Result<Box<dyn PayloadByteStream>, AirShipError> {
        let ffi_stream = self.provider.open_stream().map_err(map_ffi_error_to_core)?;
        Ok(Box::new(FfiByteStreamAdapter { stream: ffi_stream }))
    }
}

struct StorageTrustPolicy {
    storage_engine: Arc<FileStorageEngine>,
    is_authenticated_session: Arc<AtomicBool>,
}

impl IncomingTrustPolicy for StorageTrustPolicy {
    fn evaluate_sender(&self, sender_id: &str, sender_fingerprint_hex: &str) -> u16 {
        if !self.is_authenticated_session.load(Ordering::SeqCst) {
            return HTTP_STATUS_ACCEPTED_PENDING;
        }
        let Ok(peer_id) = PeerId::new(sender_id.to_string()) else {
            return HTTP_STATUS_ACCEPTED_PENDING;
        };
        let Ok(Some(stored_peer)) = self.storage_engine.find_peer_by_identifier(&peer_id) else {
            return HTTP_STATUS_ACCEPTED_PENDING;
        };
        let fingerprint_matches = stored_peer
            .fingerprint()
            .as_str()
            .eq_ignore_ascii_case(sender_fingerprint_hex);
        if stored_peer.is_trusted() && fingerprint_matches {
            HTTP_STATUS_OK
        } else {
            HTTP_STATUS_ACCEPTED_PENDING
        }
    }
}

fn map_progress_phase(phase: TransferProgressPhase) -> FfiTransferProgressPhase {
    match phase {
        TransferProgressPhase::Connecting => FfiTransferProgressPhase::Connecting,
        TransferProgressPhase::AwaitingApproval => FfiTransferProgressPhase::AwaitingApproval,
        TransferProgressPhase::Transferring {
            completed_bytes,
            total_bytes,
        } => FfiTransferProgressPhase::Transferring {
            completed_bytes,
            total_bytes,
        },
        TransferProgressPhase::Completed => FfiTransferProgressPhase::Completed,
        TransferProgressPhase::Failed(message) => FfiTransferProgressPhase::Failed { message },
    }
}

fn map_wire_manifest_to_offer(manifest: WirePackageManifest) -> FfiIncomingPackageOffer {
    let items = manifest
        .items
        .into_iter()
        .map(|item| FfiIncomingPackageItem {
            id: item.id,
            name: item.name,
            byte_size: item.byte_size,
            mime_type: item.mime_type,
            is_text_snippet: item.is_text_snippet,
            sha256_hex: item.sha256_hex,
        })
        .collect();
    FfiIncomingPackageOffer {
        package_id: manifest.package_id,
        sender_identifier: manifest.sender_id,
        sender_alias: manifest.sender_alias,
        sender_fingerprint_hex: manifest.sender_fingerprint,
        items,
    }
}

fn map_incoming_event(event: IncomingPackageEvent) -> FfiIncomingPackageEvent {
    match event {
        IncomingPackageEvent::OfferReceived(manifest) => FfiIncomingPackageEvent::OfferReceived {
            offer: map_wire_manifest_to_offer(manifest),
        },
        IncomingPackageEvent::CancelledBySender {
            package_id,
            sender_alias,
        } => FfiIncomingPackageEvent::CancelledBySender {
            package_id,
            sender_alias,
        },
    }
}

fn map_local_identity(identity: &PersistentDeviceIdentity) -> FfiLocalIdentity {
    FfiLocalIdentity {
        user_name_id: identity.user_name_id().to_string(),
        display_alias: identity.display_alias().to_string(),
        avatar_emoji: identity.avatar_emoji().to_string(),
        device_name: identity.device_name().to_string(),
        fingerprint_hex: identity.fingerprint_hex().to_string(),
        public_key_bytes: identity.public_key_bytes().to_vec(),
    }
}

fn map_outgoing_items(items: Vec<FfiOutgoingTransferItem>) -> Vec<OutgoingTransferItem> {
    items
        .into_iter()
        .map(|item| {
            let payload_source = match item.payload_source {
                FfiOutgoingPayloadSource::FilePath { path } => {
                    OutgoingPayloadSource::FilePath(PathBuf::from(path))
                }
                FfiOutgoingPayloadSource::TextContent { text } => {
                    OutgoingPayloadSource::TextContent(text)
                }
                FfiOutgoingPayloadSource::RawBytes { bytes } => {
                    OutgoingPayloadSource::RawBytes(bytes)
                }
                FfiOutgoingPayloadSource::StreamProvider { provider } => {
                    OutgoingPayloadSource::StreamProvider(Arc::new(FfiByteStreamProviderAdapter {
                        provider,
                    }))
                }
            };

            OutgoingTransferItem {
                id: item.id,
                name: item.name,
                byte_size: item.byte_size,
                mime_type: item.mime_type,
                is_text_snippet: item.is_text_snippet,
                payload_source,
            }
        })
        .collect()
}

fn map_downloaded_outcomes(outcomes: Vec<DownloadedItemOutcome>) -> Vec<FfiDownloadedItemResult> {
    outcomes
        .into_iter()
        .map(|item| FfiDownloadedItemResult {
            item_id: item.item_id,
            saved_file_path: item
                .saved_file_path
                .map(|path| path.to_string_lossy().to_string()),
            text_content: item.text_content,
        })
        .collect()
}

fn resolve_socket_address(host: &str, port: u16) -> Result<SocketAddr, FfiAirShipError> {
    if let Ok(ip_addr) = host.parse::<IpAddr>() {
        return Ok(SocketAddr::new(ip_addr, port));
    }

    let mut addrs =
        (host, port)
            .to_socket_addrs()
            .map_err(|error| FfiAirShipError::NetworkUnavailable {
                detail: format!("Failed resolving endpoint {host}:{port}: {error}"),
            })?;

    addrs
        .next()
        .ok_or_else(|| FfiAirShipError::NetworkUnavailable {
            detail: format!("No socket address resolved for {host}:{port}"),
        })
}

fn map_lock_error<T>(_: std::sync::PoisonError<T>) -> FfiAirShipError {
    FfiAirShipError::InitializationFailed {
        detail: "Controller state lock poisoned".to_string(),
    }
}

fn trust_level_from_flag(is_trusted: bool) -> TrustLevel {
    if is_trusted {
        TrustLevel::TrustedAutoDownload
    } else {
        TrustLevel::UntrustedPrompt
    }
}

#[derive(uniffi::Object)]
pub struct AirShipCoreController {
    identity_store: Arc<FileDeviceIdentityStore>,
    storage_engine: Arc<FileStorageEngine>,
    downloads_directory: PathBuf,
    default_alias: String,
    is_authenticated_session: Arc<AtomicBool>,
    receiver: Mutex<Option<Arc<TcpPackageReceiver>>>,
    outgoing_cancel_flag: Mutex<Arc<AtomicBool>>,
    transfer_client: TcpTransferClient,
}

#[uniffi::export]
impl AirShipCoreController {
    #[uniffi::constructor]
    pub fn new(
        storage_directory: String,
        downloads_directory: String,
        default_alias: String,
    ) -> Result<Arc<Self>, FfiAirShipError> {
        let storage_path = PathBuf::from(storage_directory);
        let downloads_path = PathBuf::from(downloads_directory);
        let identity_store = Arc::new(FileDeviceIdentityStore::new(storage_path.clone()));
        let _initial_identity = identity_store.load_or_create_identity(&default_alias)?;
        let storage_engine = Arc::new(FileStorageEngine::open(storage_path)?);
        let initial_cancel_flag = Arc::new(AtomicBool::new(false));

        Ok(Arc::new(Self {
            identity_store,
            storage_engine,
            downloads_directory: downloads_path,
            default_alias,
            is_authenticated_session: Arc::new(AtomicBool::new(false)),
            receiver: Mutex::new(None),
            outgoing_cancel_flag: Mutex::new(initial_cancel_flag),
            transfer_client: TcpTransferClient::new(),
        }))
    }

    pub fn set_authenticated_session(&self, is_authenticated: bool) {
        self.is_authenticated_session
            .store(is_authenticated, Ordering::SeqCst);
    }

    pub fn is_authenticated_session(&self) -> bool {
        self.is_authenticated_session.load(Ordering::SeqCst)
    }

    pub fn get_local_identity(&self) -> Result<FfiLocalIdentity, FfiAirShipError> {
        let identity = self
            .identity_store
            .load_or_create_identity(&self.default_alias)?;
        Ok(map_local_identity(&identity))
    }

    pub fn get_local_user_name_id(&self) -> Result<String, FfiAirShipError> {
        Ok(self.get_local_identity()?.user_name_id)
    }

    pub fn get_local_display_alias(&self) -> Result<String, FfiAirShipError> {
        Ok(self.get_local_identity()?.display_alias)
    }

    pub fn get_local_avatar_emoji(&self) -> Result<String, FfiAirShipError> {
        Ok(self.get_local_identity()?.avatar_emoji)
    }

    pub fn get_local_device_name(&self) -> Result<String, FfiAirShipError> {
        Ok(self.get_local_identity()?.device_name)
    }

    pub fn get_local_fingerprint(&self) -> Result<String, FfiAirShipError> {
        Ok(self.get_local_identity()?.fingerprint_hex)
    }

    pub fn update_local_alias(
        &self,
        updated_alias: String,
    ) -> Result<FfiLocalIdentity, FfiAirShipError> {
        let updated = self.identity_store.update_display_alias(&updated_alias)?;
        Ok(map_local_identity(&updated))
    }

    pub fn update_local_avatar_emoji(
        &self,
        updated_emoji: String,
    ) -> Result<FfiLocalIdentity, FfiAirShipError> {
        let updated = self.identity_store.update_avatar_emoji(&updated_emoji)?;
        Ok(map_local_identity(&updated))
    }

    pub fn update_local_device_name(
        &self,
        updated_device_name: String,
    ) -> Result<FfiLocalIdentity, FfiAirShipError> {
        let updated = self
            .identity_store
            .update_device_name(&updated_device_name)?;
        Ok(map_local_identity(&updated))
    }

    pub fn reset_local_identity(
        &self,
        default_alias: String,
    ) -> Result<FfiLocalIdentity, FfiAirShipError> {
        let regenerated = self.identity_store.regenerate_identity(&default_alias)?;
        Ok(map_local_identity(&regenerated))
    }

    pub fn start_listening(
        &self,
        bind_host: String,
        port: u16,
        event_callback: Box<dyn FfiIncomingEventCallback>,
    ) -> Result<u16, FfiAirShipError> {
        self.stop_listening()?;
        let socket_address = resolve_socket_address(&bind_host, port)?;
        let adapter = Arc::new(IncomingEventCallbackAdapter {
            callback: event_callback,
        });
        let trust_policy = Arc::new(StorageTrustPolicy {
            storage_engine: Arc::clone(&self.storage_engine),
            is_authenticated_session: Arc::clone(&self.is_authenticated_session),
        });
        let receiver = Arc::new(TcpPackageReceiver::with_trust_policy(
            self.downloads_directory.clone(),
            adapter,
            trust_policy,
        ));

        let assigned_port = receiver.bind_socket_address(socket_address)?;
        let mut guard = self.receiver.lock().map_err(map_lock_error)?;
        *guard = Some(receiver);
        Ok(assigned_port)
    }

    pub fn stop_listening(&self) -> Result<(), FfiAirShipError> {
        let existing_receiver = {
            let mut guard = self.receiver.lock().map_err(map_lock_error)?;
            guard.take()
        };

        if let Some(receiver) = existing_receiver {
            receiver.stop_listening()?;
        }

        Ok(())
    }

    pub fn bound_listening_port(&self) -> Result<Option<u16>, FfiAirShipError> {
        let guard = self.receiver.lock().map_err(map_lock_error)?;
        match guard.as_ref() {
            Some(receiver) => Ok(receiver.bound_port()?),
            None => Ok(None),
        }
    }

    pub fn is_listening(&self) -> bool {
        let Ok(guard) = self.receiver.lock() else {
            return false;
        };

        guard
            .as_ref()
            .is_some_and(|receiver| receiver.is_listening())
    }

    pub fn list_all_peers(&self) -> Result<Vec<FfiPeerInfo>, FfiAirShipError> {
        let peer_entities = self.storage_engine.list_all_peers()?;
        let mapped = peer_entities
            .into_iter()
            .map(|entity| FfiPeerInfo {
                peer_identifier: entity.peer_identifier().as_str().to_string(),
                display_alias: entity.display_alias().to_string(),
                avatar_emoji: entity.avatar_emoji().to_string(),
                device_name: entity.device_name().to_string(),
                fingerprint_hex: entity.fingerprint().as_str().to_string(),
                is_trusted: entity.is_trusted(),
            })
            .collect();

        Ok(mapped)
    }

    pub fn add_peer(
        &self,
        peer_identifier: String,
        display_alias: String,
        fingerprint_hex: String,
        is_trusted: bool,
        avatar_emoji: String,
        device_name: String,
    ) -> Result<(), FfiAirShipError> {
        let peer_id = PeerId::new(peer_identifier)?;
        let fingerprint = CryptoHash::from_hex(fingerprint_hex)?;
        let entity = PeerEntity::new(
            peer_id,
            display_alias,
            fingerprint,
            trust_level_from_flag(is_trusted),
        )
        .with_avatar_emoji(avatar_emoji)
        .with_device_name(device_name);

        self.storage_engine.save_peer(entity)?;
        Ok(())
    }

    pub fn set_peer_trust_status(
        &self,
        peer_identifier: String,
        is_trusted: bool,
    ) -> Result<(), FfiAirShipError> {
        let peer_id = PeerId::new(peer_identifier)?;
        self.storage_engine
            .update_trust_level(&peer_id, trust_level_from_flag(is_trusted))?;

        Ok(())
    }

    pub fn remove_peer(&self, peer_identifier: String) -> Result<bool, FfiAirShipError> {
        let peer_id = PeerId::new(peer_identifier)?;
        Ok(self.storage_engine.delete_peer(&peer_id)?)
    }

    pub fn evaluate_sender_trust(
        &self,
        sender_identifier: String,
        sender_fingerprint_hex: String,
        is_authenticated_session: bool,
    ) -> Result<FfiTransferDecision, FfiAirShipError> {
        if !is_authenticated_session {
            return Ok(FfiTransferDecision::RequireManualApproval {
                status_code: HTTP_STATUS_ACCEPTED_PENDING,
            });
        }

        let Ok(peer_id) = PeerId::new(sender_identifier) else {
            return Ok(FfiTransferDecision::RequireManualApproval {
                status_code: HTTP_STATUS_ACCEPTED_PENDING,
            });
        };
        let Some(stored_peer) = self.storage_engine.find_peer_by_identifier(&peer_id)? else {
            return Ok(FfiTransferDecision::RequireManualApproval {
                status_code: HTTP_STATUS_ACCEPTED_PENDING,
            });
        };
        let fingerprint_matches = stored_peer
            .fingerprint()
            .as_str()
            .eq_ignore_ascii_case(&sender_fingerprint_hex);

        if stored_peer.is_trusted() && fingerprint_matches {
            return Ok(FfiTransferDecision::AutoDownloadDirectly {
                status_code: HTTP_STATUS_OK,
            });
        }

        Ok(FfiTransferDecision::RequireManualApproval {
            status_code: HTTP_STATUS_ACCEPTED_PENDING,
        })
    }

    pub fn send_package(
        &self,
        host: String,
        port: u16,
        items: Vec<FfiOutgoingTransferItem>,
        progress_callback: Box<dyn FfiTransferProgressCallback>,
    ) -> Result<(), FfiAirShipError> {
        let socket_address = resolve_socket_address(&host, port)?;
        let identity = self
            .identity_store
            .load_or_create_identity(&self.default_alias)?;
        let sender_identity = TransferSenderIdentity {
            user_name_id: identity.user_name_id().to_string(),
            display_alias: identity.display_alias().to_string(),
            fingerprint_hex: identity.fingerprint_hex().to_string(),
        };
        let mapped_items = map_outgoing_items(items);
        let cancel_flag = self.reset_outgoing_cancel_flag()?;
        let adapter = ProgressCallbackAdapter {
            callback: progress_callback,
        };

        self.transfer_client.send_items(
            socket_address,
            &sender_identity,
            &mapped_items,
            &cancel_flag,
            &adapter,
        )?;

        Ok(())
    }

    pub fn cancel_outgoing_transfer(&self) {
        if let Ok(guard) = self.outgoing_cancel_flag.lock() {
            guard.store(true, Ordering::SeqCst);
        }
    }

    pub fn download_incoming_items(
        &self,
        package_id: String,
        item_ids: Vec<String>,
        progress_callback: Box<dyn FfiTransferProgressCallback>,
    ) -> Result<Vec<FfiDownloadedItemResult>, FfiAirShipError> {
        let receiver = self.active_receiver()?;
        let adapter = Arc::new(ProgressCallbackAdapter {
            callback: progress_callback,
        });
        let outcomes = receiver.download_incoming_items(&package_id, &item_ids, adapter)?;

        Ok(map_downloaded_outcomes(outcomes))
    }

    pub fn finish_incoming_package(&self, package_id: String) -> Result<(), FfiAirShipError> {
        if let Ok(receiver) = self.active_receiver() {
            receiver.finish_incoming_package(&package_id)?;
        }

        Ok(())
    }

    pub fn reject_incoming_package(
        &self,
        package_id: String,
        reason: String,
    ) -> Result<(), FfiAirShipError> {
        if let Ok(receiver) = self.active_receiver() {
            receiver.reject_incoming_package(&package_id, &reason)?;
        }

        Ok(())
    }
}

impl AirShipCoreController {
    fn reset_outgoing_cancel_flag(&self) -> Result<Arc<AtomicBool>, FfiAirShipError> {
        let fresh_flag = Arc::new(AtomicBool::new(false));
        let mut guard = self.outgoing_cancel_flag.lock().map_err(map_lock_error)?;
        *guard = Arc::clone(&fresh_flag);

        Ok(fresh_flag)
    }

    fn active_receiver(&self) -> Result<Arc<TcpPackageReceiver>, FfiAirShipError> {
        let guard = self.receiver.lock().map_err(map_lock_error)?;
        guard.as_ref().map(Arc::clone).ok_or_else(|| {
            AirShipError::TransferFailed {
                message: "Incoming listener is not running".to_string(),
            }
            .into()
        })
    }
}
