use std::fmt::{self, Debug, Formatter};
use std::path::{Component, Path, PathBuf};
use std::sync::Arc;

use airship_domain::constants::HTTP_STATUS_ACCEPTED_PENDING;
use airship_primitives::errors::AirShipError;
use uuid::Uuid;

use crate::wire_messages::WirePackageManifest;

pub trait PayloadByteStream: Send {
    fn read_chunk(&mut self, max_bytes: usize) -> Result<Vec<u8>, AirShipError>;
}

pub trait PayloadByteStreamProvider: Send + Sync {
    fn open_stream(&self) -> Result<Box<dyn PayloadByteStream>, AirShipError>;
}

pub trait IncomingTrustPolicy: Send + Sync {
    fn evaluate_sender(&self, sender_id: &str, sender_fingerprint_hex: &str) -> u16;
}

#[derive(Debug, Default)]
pub struct ManualApprovalTrustPolicy;

impl IncomingTrustPolicy for ManualApprovalTrustPolicy {
    fn evaluate_sender(&self, _sender_id: &str, _sender_fingerprint_hex: &str) -> u16 {
        HTTP_STATUS_ACCEPTED_PENDING
    }
}

#[derive(Clone)]
pub enum OutgoingPayloadSource {
    FilePath(PathBuf),
    TextContent(String),
    RawBytes(Vec<u8>),
    StreamProvider(Arc<dyn PayloadByteStreamProvider>),
}

impl Debug for OutgoingPayloadSource {
    fn fmt(&self, formatter: &mut Formatter<'_>) -> fmt::Result {
        match self {
            Self::FilePath(path) => formatter.debug_tuple("FilePath").field(path).finish(),
            Self::TextContent(text) => formatter.debug_tuple("TextContent").field(text).finish(),
            Self::RawBytes(bytes) => formatter
                .debug_tuple("RawBytes")
                .field(&bytes.len())
                .finish(),
            Self::StreamProvider(_) => formatter.write_str("StreamProvider(<dyn>)"),
        }
    }
}

#[derive(Debug, Clone)]
pub struct OutgoingTransferItem {
    pub id: String,
    pub name: String,
    pub byte_size: u64,
    pub mime_type: String,
    pub is_text_snippet: bool,
    pub payload_source: OutgoingPayloadSource,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TransferSenderIdentity {
    pub user_name_id: String,
    pub display_alias: String,
    pub fingerprint_hex: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TransferProgressPhase {
    Connecting,
    AwaitingApproval,
    Transferring {
        completed_bytes: u64,
        total_bytes: u64,
    },
    Completed,
    Failed(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum IncomingPackageEvent {
    OfferReceived(WirePackageManifest),
    CancelledBySender {
        package_id: String,
        sender_alias: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DownloadedItemOutcome {
    pub item_id: String,
    pub saved_file_path: Option<PathBuf>,
    pub text_content: Option<String>,
}

pub trait TransferProgressListener: Send + Sync {
    fn on_progress(&self, phase: TransferProgressPhase);
}

pub trait IncomingEventListener: Send + Sync {
    fn on_event(&self, event: IncomingPackageEvent);
}

#[derive(Debug, Default)]
pub struct NoopProgressListener;

impl TransferProgressListener for NoopProgressListener {
    fn on_progress(&self, _phase: TransferProgressPhase) {}
}

fn split_filename_stem_and_extension(file_name: &str) -> (&str, Option<&str>) {
    let path = Path::new(file_name);
    let stem = path
        .file_stem()
        .and_then(|value| value.to_str())
        .unwrap_or(file_name);
    let extension = path.extension().and_then(|value| value.to_str());

    (stem, extension)
}

pub fn sanitized_download_filename(candidate_name: &str) -> String {
    let last_segment = Path::new(candidate_name)
        .components()
        .next_back()
        .and_then(|component| match component {
            Component::Normal(name) => name.to_str(),
            _ => None,
        })
        .unwrap_or("");
    let cleaned = last_segment
        .replace(['/', '\\', '\0'], "_")
        .trim()
        .to_string();

    if cleaned.is_empty() || cleaned == "." || cleaned == ".." {
        let short_id = Uuid::new_v4().simple().to_string();
        let suffix: String = short_id.chars().take(8).collect();
        return format!("AirShip_Item_{suffix}");
    }

    cleaned
}

pub fn unique_destination_file_path(directory: &Path, preferred_filename: &str) -> PathBuf {
    let safe_name = sanitized_download_filename(preferred_filename);
    let initial_path = directory.join(&safe_name);
    if !initial_path.exists() {
        return initial_path;
    }

    let (stem, extension) = split_filename_stem_and_extension(&safe_name);
    let mut attempt: usize = 1;
    loop {
        let suffixed_name = match extension {
            Some(ext) if !ext.is_empty() => format!("{stem} ({attempt}).{ext}"),
            _ => format!("{stem} ({attempt})"),
        };

        let candidate_path = directory.join(suffixed_name);
        if !candidate_path.exists() {
            return candidate_path;
        }

        attempt += 1;
    }
}
