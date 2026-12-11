use std::fmt::{Display, Formatter, Result as FmtResult};
use std::sync::Arc;

use airship_primitives::errors::AirShipError;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Error)]
pub enum FfiAirShipError {
    InitializationFailed { detail: String },
    PeerNotFound { peer_identifier: String },
    TransferRejected { reason: String },
    NetworkUnavailable { detail: String },
    TransferFailed { detail: String },
    TransferCancelled,
    ChecksumMismatch { item_name: String },
    EmptyPayload,
    InvalidPayload { detail: String },
}

impl Display for FfiAirShipError {
    fn fmt(&self, formatter: &mut Formatter<'_>) -> FmtResult {
        match self {
            Self::InitializationFailed { detail } => {
                write!(formatter, "Failed to initialize shared core: {detail}")
            }
            Self::PeerNotFound { peer_identifier } => {
                write!(formatter, "Peer not found: {peer_identifier}")
            }
            Self::TransferRejected { reason } => write!(formatter, "Transfer rejected: {reason}"),
            Self::NetworkUnavailable { detail } => {
                write!(formatter, "Local network interface unavailable: {detail}")
            }
            Self::TransferFailed { detail } => write!(formatter, "Transfer failed: {detail}"),
            Self::TransferCancelled => write!(formatter, "Transfer cancelled"),
            Self::ChecksumMismatch { item_name } => {
                write!(formatter, "Integrity check failed for {item_name}")
            }
            Self::EmptyPayload => write!(formatter, "Payload cannot be empty"),
            Self::InvalidPayload { detail } => write!(formatter, "Invalid payload: {detail}"),
        }
    }
}

impl std::error::Error for FfiAirShipError {}

impl From<AirShipError> for FfiAirShipError {
    fn from(error: AirShipError) -> Self {
        match error {
            AirShipError::EmptyPayload => Self::EmptyPayload,
            AirShipError::InvalidChunkIndex { .. } => Self::InvalidPayload {
                detail: error.to_string(),
            },
            AirShipError::InvalidFingerprintLength { .. }
            | AirShipError::InvalidPublicKeyLength { .. }
            | AirShipError::InvalidIdentifier { .. }
            | AirShipError::InvalidPayload { .. } => Self::InvalidPayload {
                detail: error.to_string(),
            },
            AirShipError::PeerNotFound { peer_identifier } => {
                Self::PeerNotFound { peer_identifier }
            }
            AirShipError::StorageFailure { message } => {
                Self::InitializationFailed { detail: message }
            }
            AirShipError::NetworkFailure { message }
            | AirShipError::TlsHandshakeFailed { message } => {
                Self::NetworkUnavailable { detail: message }
            }
            AirShipError::TransferRejected { reason } => Self::TransferRejected { reason },
            AirShipError::TransferCancelled => Self::TransferCancelled,
            AirShipError::ChecksumMismatch { item_name } => Self::ChecksumMismatch { item_name },
            AirShipError::TransferFailed { message } => Self::TransferFailed { detail: message },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLocalIdentity {
    pub user_name_id: String,
    pub display_alias: String,
    pub avatar_emoji: String,
    pub device_name: String,
    pub fingerprint_hex: String,
    pub public_key_bytes: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPeerInfo {
    pub peer_identifier: String,
    pub display_alias: String,
    pub avatar_emoji: String,
    pub device_name: String,
    pub fingerprint_hex: String,
    pub is_trusted: bool,
}

#[uniffi::export(with_foreign)]
pub trait FfiPayloadByteStream: Send + Sync {
    fn read_chunk(&self, max_bytes: u64) -> Result<Vec<u8>, FfiAirShipError>;
}

#[uniffi::export(with_foreign)]
pub trait FfiPayloadByteStreamProvider: Send + Sync {
    fn open_stream(&self) -> Result<Arc<dyn FfiPayloadByteStream>, FfiAirShipError>;
}

#[derive(Clone, uniffi::Enum)]
pub enum FfiOutgoingPayloadSource {
    FilePath {
        path: String,
    },
    TextContent {
        text: String,
    },
    RawBytes {
        bytes: Vec<u8>,
    },
    StreamProvider {
        provider: Arc<dyn FfiPayloadByteStreamProvider>,
    },
}

#[derive(Clone, uniffi::Record)]
pub struct FfiOutgoingTransferItem {
    pub id: String,
    pub name: String,
    pub byte_size: u64,
    pub mime_type: String,
    pub is_text_snippet: bool,
    pub payload_source: FfiOutgoingPayloadSource,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIncomingPackageItem {
    pub id: String,
    pub name: String,
    pub byte_size: u64,
    pub mime_type: String,
    pub is_text_snippet: bool,
    pub sha256_hex: String,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIncomingPackageOffer {
    pub package_id: String,
    pub sender_identifier: String,
    pub sender_alias: String,
    pub sender_fingerprint_hex: String,
    pub items: Vec<FfiIncomingPackageItem>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadedItemResult {
    pub item_id: String,
    pub saved_file_path: Option<String>,
    pub text_content: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTransferProgressPhase {
    Connecting,
    AwaitingApproval,
    Transferring {
        completed_bytes: u64,
        total_bytes: u64,
    },
    Completed,
    Failed {
        message: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiIncomingPackageEvent {
    OfferReceived {
        offer: FfiIncomingPackageOffer,
    },
    CancelledBySender {
        package_id: String,
        sender_alias: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTransferDecision {
    AutoDownloadDirectly { status_code: u16 },
    RequireManualApproval { status_code: u16 },
}

#[uniffi::export(callback_interface)]
pub trait FfiTransferProgressCallback: Send + Sync {
    fn on_progress(&self, phase: FfiTransferProgressPhase);
}

#[uniffi::export(callback_interface)]
pub trait FfiIncomingEventCallback: Send + Sync {
    fn on_event(&self, event: FfiIncomingPackageEvent);
}
