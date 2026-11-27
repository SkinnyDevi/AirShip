use std::fmt::{Display, Formatter, Result as FmtResult};

use airship_primitives::errors::AirShipError;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPeerInfo {
    pub peer_identifier: String,
    pub display_alias: String,
    pub fingerprint_hex: String,
    pub is_trusted: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiManifestSummary {
    pub package_identifier: String,
    pub sender_identifier: String,
    pub item_count: u32,
    pub total_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiOutgoingItem {
    pub item_name: String,
    pub mime_type: String,
    pub payload_bytes: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReceivedPackage {
    pub item_payloads: Vec<Vec<u8>>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Error)]
pub enum FfiError {
    EmptyPayload,
    InvalidIdentifier { reason: String },
    PeerNotFound { peer_identifier: String },
    StorageFailure { message: String },
    NetworkFailure { message: String },
    TlsHandshakeFailed { message: String },
    TransferRejected { reason: String },
}

impl Display for FfiError {
    fn fmt(&self, formatter: &mut Formatter<'_>) -> FmtResult {
        match self {
            Self::EmptyPayload => write!(formatter, "Payload cannot be empty"),
            Self::InvalidIdentifier { reason } => write!(formatter, "Invalid identifier: {reason}"),
            Self::PeerNotFound { peer_identifier } => {
                write!(formatter, "Peer not found: {peer_identifier}")
            }
            Self::StorageFailure { message } => write!(formatter, "Storage failure: {message}"),
            Self::NetworkFailure { message } => write!(formatter, "Network failure: {message}"),
            Self::TlsHandshakeFailed { message } => {
                write!(formatter, "TLS handshake failed: {message}")
            }
            Self::TransferRejected { reason } => write!(formatter, "Transfer rejected: {reason}"),
        }
    }
}

impl std::error::Error for FfiError {}

impl From<AirShipError> for FfiError {
    fn from(error: AirShipError) -> Self {
        match error {
            AirShipError::EmptyPayload => Self::EmptyPayload,
            AirShipError::PeerNotFound { peer_identifier } => {
                Self::PeerNotFound { peer_identifier }
            }
            AirShipError::StorageFailure { message } => Self::StorageFailure { message },
            AirShipError::NetworkFailure { message } => Self::NetworkFailure { message },
            AirShipError::TlsHandshakeFailed { message } => Self::TlsHandshakeFailed { message },
            AirShipError::TransferRejected { reason } => Self::TransferRejected { reason },
            other_error => Self::InvalidIdentifier {
                reason: other_error.to_string(),
            },
        }
    }
}
