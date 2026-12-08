use std::collections::HashMap;
use std::fs::File;
use std::io::Read;
use std::net::{SocketAddr, TcpStream};
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use airship_domain::manifest::PackageManifest;
use airship_domain::peer_entity::PeerEntity;
use airship_primitives::bytebuffer::ByteBuffer;
use airship_primitives::cryptohash::{
    compute_bytes_sha256_hex, compute_file_sha256_hex, encode_lowercase_hex,
};
use airship_primitives::errors::AirShipError;

use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::constants::{STREAM_IO_TIMEOUT_SECONDS, TRANSFER_CHUNK_BYTE_SIZE};
use crate::network_interfaces::PackageSender;
use crate::tcp_connection::{
    PollFrameOutcome, configure_stream_timeouts, poll_next_frame, send_error_frame_ignoring_io,
};
use crate::transfer_models::{
    NoopProgressListener, OutgoingPayloadSource, OutgoingTransferItem, PayloadByteStreamProvider,
    TransferProgressListener, TransferProgressPhase, TransferSenderIdentity,
};
use crate::wire_messages::{
    WIRE_CANCELLED_BY_SENDER_MESSAGE, WireItemCompletePayload, WireItemHeaderPayload,
    WireItemRequestPayload, WireManifestItem, WirePackageManifest, decode_error_message,
    decode_json_payload, decode_rejection_reason, encode_json_frame,
};
use crate::wire_protocol::{WireFrame, WireFrameKind};

struct PreparedTransferPackage {
    manifest: WirePackageManifest,
    items_by_id: HashMap<String, OutgoingTransferItem>,
    wire_items_by_id: HashMap<String, WireManifestItem>,
    total_bytes: u64,
}

struct TransferExchangeContext<'a> {
    items_by_id: &'a HashMap<String, OutgoingTransferItem>,
    wire_items_by_id: &'a HashMap<String, WireManifestItem>,
    total_bytes: u64,
    cancel_flag: &'a AtomicBool,
    progress_listener: &'a dyn TransferProgressListener,
}

fn measure_file_and_sha256(file_path: &Path) -> Result<(u64, String), AirShipError> {
    let metadata = std::fs::metadata(file_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed reading outgoing file metadata: {error}"),
    })?;

    let sha256_hex = compute_file_sha256_hex(file_path)?;
    Ok((metadata.len(), sha256_hex))
}

fn measure_stream_and_sha256(
    provider: &dyn PayloadByteStreamProvider,
) -> Result<(u64, String), AirShipError> {
    let mut byte_stream = provider.open_stream()?;
    let mut hasher = Sha256::new();
    let mut total_bytes: u64 = 0;

    loop {
        let chunk = byte_stream.read_chunk(TRANSFER_CHUNK_BYTE_SIZE)?;
        if chunk.is_empty() {
            return Ok((total_bytes, encode_lowercase_hex(&hasher.finalize())));
        }

        hasher.update(&chunk);
        total_bytes = total_bytes.saturating_add(chunk.len() as u64);
    }
}

fn build_wire_item(item: &OutgoingTransferItem) -> Result<(WireManifestItem, u64), AirShipError> {
    let (byte_size, is_text_snippet, sha256_hex) = match &item.payload_source {
        OutgoingPayloadSource::FilePath(file_path) => {
            let (measured_size, digest) = measure_file_and_sha256(file_path)?;
            (measured_size, item.is_text_snippet, digest)
        }
        OutgoingPayloadSource::TextContent(text_payload) => {
            let raw_bytes = text_payload.as_bytes();
            (
                raw_bytes.len() as u64,
                true,
                compute_bytes_sha256_hex(raw_bytes),
            )
        }
        OutgoingPayloadSource::RawBytes(raw_bytes) => (
            raw_bytes.len() as u64,
            item.is_text_snippet,
            compute_bytes_sha256_hex(raw_bytes),
        ),
        OutgoingPayloadSource::StreamProvider(provider) => {
            let (measured_size, digest) = measure_stream_and_sha256(provider.as_ref())?;
            (measured_size, item.is_text_snippet, digest)
        }
    };

    let wire_item = WireManifestItem {
        id: item.id.clone(),
        name: item.name.clone(),
        byte_size,
        mime_type: item.mime_type.clone(),
        is_text_snippet,
        sha256_hex,
    };

    Ok((wire_item, byte_size))
}

fn prepare_transfer_package(
    sender_identity: &TransferSenderIdentity,
    items: &[OutgoingTransferItem],
) -> Result<PreparedTransferPackage, AirShipError> {
    if items.is_empty() {
        return Err(AirShipError::InvalidPayload {
            message: "Cannot send an empty package".to_string(),
        });
    }
    let mut wire_items = Vec::with_capacity(items.len());
    let mut items_by_id = HashMap::with_capacity(items.len());
    let mut wire_items_by_id = HashMap::with_capacity(items.len());
    let mut total_bytes: u64 = 0;

    for item in items {
        let (wire_item, item_bytes) = build_wire_item(item)?;
        total_bytes = total_bytes.saturating_add(item_bytes);
        items_by_id.insert(item.id.clone(), item.clone());
        wire_items_by_id.insert(wire_item.id.clone(), wire_item.clone());
        wire_items.push(wire_item);
    }

    let manifest = WirePackageManifest {
        package_id: Uuid::new_v4().to_string(),
        sender_id: sender_identity.user_name_id.clone(),
        sender_alias: sender_identity.display_alias.clone(),
        sender_fingerprint: sender_identity.fingerprint_hex.clone(),
        items: wire_items,
    };

    Ok(PreparedTransferPackage {
        manifest,
        items_by_id,
        wire_items_by_id,
        total_bytes,
    })
}

fn abort_if_cancelled(
    stream: &mut TcpStream,
    cancel_flag: &AtomicBool,
) -> Result<(), AirShipError> {
    if !cancel_flag.load(Ordering::SeqCst) {
        return Ok(());
    }

    send_error_frame_ignoring_io(stream, WIRE_CANCELLED_BY_SENDER_MESSAGE);
    Err(AirShipError::TransferCancelled)
}

fn write_chunk_and_notify(
    stream: &mut TcpStream,
    chunk_bytes: &[u8],
    cumulative_sent: &mut u64,
    total_bytes: u64,
    progress_listener: &dyn TransferProgressListener,
) -> Result<(), AirShipError> {
    let chunk_frame = WireFrame::new(WireFrameKind::ItemChunk, chunk_bytes.to_vec())?;
    chunk_frame.write_to_stream(stream)?;
    *cumulative_sent = cumulative_sent.saturating_add(chunk_bytes.len() as u64);
    progress_listener.on_progress(TransferProgressPhase::Transferring {
        completed_bytes: *cumulative_sent,
        total_bytes: total_bytes.max(*cumulative_sent),
    });

    Ok(())
}

fn stream_memory_chunks(
    stream: &mut TcpStream,
    raw_bytes: &[u8],
    initial_sent_bytes: u64,
    total_bytes: u64,
    cancel_flag: &AtomicBool,
    progress_listener: &dyn TransferProgressListener,
) -> Result<u64, AirShipError> {
    let mut cumulative_sent = initial_sent_bytes;
    for chunk_slice in raw_bytes.chunks(TRANSFER_CHUNK_BYTE_SIZE) {
        abort_if_cancelled(stream, cancel_flag)?;
        write_chunk_and_notify(
            stream,
            chunk_slice,
            &mut cumulative_sent,
            total_bytes,
            progress_listener,
        )?;
    }

    Ok(cumulative_sent)
}

fn stream_file_chunks(
    stream: &mut TcpStream,
    file_path: &Path,
    initial_sent_bytes: u64,
    total_bytes: u64,
    cancel_flag: &AtomicBool,
    progress_listener: &dyn TransferProgressListener,
) -> Result<u64, AirShipError> {
    let mut file = File::open(file_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed opening outgoing file: {error}"),
    })?;
    let mut buffer = vec![0u8; TRANSFER_CHUNK_BYTE_SIZE];
    let mut cumulative_sent = initial_sent_bytes;

    loop {
        abort_if_cancelled(stream, cancel_flag)?;
        let bytes_read = file
            .read(&mut buffer)
            .map_err(|error| AirShipError::StorageFailure {
                message: format!("Failed reading outgoing file: {error}"),
            })?;

        if bytes_read == 0 {
            return Ok(cumulative_sent);
        }

        write_chunk_and_notify(
            stream,
            &buffer[..bytes_read],
            &mut cumulative_sent,
            total_bytes,
            progress_listener,
        )?;
    }
}

fn stream_provider_chunks(
    stream: &mut TcpStream,
    provider: &dyn PayloadByteStreamProvider,
    initial_sent_bytes: u64,
    total_bytes: u64,
    cancel_flag: &AtomicBool,
    progress_listener: &dyn TransferProgressListener,
) -> Result<u64, AirShipError> {
    let mut byte_stream = provider.open_stream()?;
    let mut cumulative_sent = initial_sent_bytes;

    loop {
        abort_if_cancelled(stream, cancel_flag)?;
        let chunk = byte_stream.read_chunk(TRANSFER_CHUNK_BYTE_SIZE)?;
        if chunk.is_empty() {
            return Ok(cumulative_sent);
        }

        write_chunk_and_notify(
            stream,
            &chunk,
            &mut cumulative_sent,
            total_bytes,
            progress_listener,
        )?;
    }
}

fn stream_single_item(
    stream: &mut TcpStream,
    item: &OutgoingTransferItem,
    wire_item: &WireManifestItem,
    initial_sent_bytes: u64,
    context: &TransferExchangeContext<'_>,
) -> Result<u64, AirShipError> {
    let header_payload = WireItemHeaderPayload {
        item_id: wire_item.id.clone(),
        byte_size: wire_item.byte_size,
        sha256_hex: wire_item.sha256_hex.clone(),
    };
    encode_json_frame(WireFrameKind::ItemHeader, &header_payload)?.write_to_stream(stream)?;

    let updated_sent_bytes = match &item.payload_source {
        OutgoingPayloadSource::FilePath(file_path) => stream_file_chunks(
            stream,
            file_path,
            initial_sent_bytes,
            context.total_bytes,
            context.cancel_flag,
            context.progress_listener,
        )?,
        OutgoingPayloadSource::TextContent(text_payload) => stream_memory_chunks(
            stream,
            text_payload.as_bytes(),
            initial_sent_bytes,
            context.total_bytes,
            context.cancel_flag,
            context.progress_listener,
        )?,
        OutgoingPayloadSource::RawBytes(raw_bytes) => stream_memory_chunks(
            stream,
            raw_bytes,
            initial_sent_bytes,
            context.total_bytes,
            context.cancel_flag,
            context.progress_listener,
        )?,
        OutgoingPayloadSource::StreamProvider(provider) => stream_provider_chunks(
            stream,
            provider.as_ref(),
            initial_sent_bytes,
            context.total_bytes,
            context.cancel_flag,
            context.progress_listener,
        )?,
    };

    let done_payload = WireItemCompletePayload {
        item_id: wire_item.id.clone(),
    };
    encode_json_frame(WireFrameKind::ItemComplete, &done_payload)?.write_to_stream(stream)?;
    Ok(updated_sent_bytes)
}

fn stream_requested_items(
    stream: &mut TcpStream,
    requested_ids: &[String],
    initial_sent_bytes: u64,
    context: &TransferExchangeContext<'_>,
) -> Result<u64, AirShipError> {
    let mut cumulative_sent = initial_sent_bytes;
    for item_id in requested_ids {
        let outgoing_item =
            context
                .items_by_id
                .get(item_id)
                .ok_or_else(|| AirShipError::TransferFailed {
                    message: format!("Recipient requested unknown item: {item_id}"),
                })?;

        let wire_item =
            context
                .wire_items_by_id
                .get(item_id)
                .ok_or_else(|| AirShipError::TransferFailed {
                    message: format!("Missing wire metadata for item: {item_id}"),
                })?;

        cumulative_sent =
            stream_single_item(stream, outgoing_item, wire_item, cumulative_sent, context)?;
    }

    Ok(cumulative_sent)
}

enum ExchangeStepOutcome {
    Continue(u64),
    Completed,
}

fn handle_incoming_exchange_frame(
    stream: &mut TcpStream,
    frame: &WireFrame,
    sent_bytes: u64,
    context: &TransferExchangeContext<'_>,
) -> Result<ExchangeStepOutcome, AirShipError> {
    match frame.frame_kind() {
        WireFrameKind::ManifestPending => {
            context
                .progress_listener
                .on_progress(TransferProgressPhase::AwaitingApproval);
            Ok(ExchangeStepOutcome::Continue(sent_bytes))
        }
        WireFrameKind::RequestItems => {
            let request: WireItemRequestPayload = decode_json_payload(frame)?;
            let updated_sent =
                stream_requested_items(stream, &request.item_ids, sent_bytes, context)?;
            Ok(ExchangeStepOutcome::Continue(updated_sent))
        }
        WireFrameKind::TransferComplete => {
            context
                .progress_listener
                .on_progress(TransferProgressPhase::Completed);
            Ok(ExchangeStepOutcome::Completed)
        }
        WireFrameKind::TransferRejected => Err(AirShipError::TransferRejected {
            reason: decode_rejection_reason(frame),
        }),
        WireFrameKind::TransferError => Err(AirShipError::TransferFailed {
            message: decode_error_message(frame),
        }),
        _ => Err(AirShipError::TransferFailed {
            message: "Unexpected response frame from recipient".to_string(),
        }),
    }
}

fn drive_transfer_exchange(
    stream: &mut TcpStream,
    context: &TransferExchangeContext<'_>,
) -> Result<(), AirShipError> {
    let mut sent_bytes: u64 = 0;
    loop {
        abort_if_cancelled(stream, context.cancel_flag)?;
        match poll_next_frame(stream)? {
            PollFrameOutcome::Timeout => continue,
            PollFrameOutcome::Eof => {
                return Err(AirShipError::TransferFailed {
                    message: "Recipient closed connection unexpectedly".to_string(),
                });
            }
            PollFrameOutcome::Frame(frame) => {
                match handle_incoming_exchange_frame(stream, &frame, sent_bytes, context)? {
                    ExchangeStepOutcome::Continue(updated_sent) => sent_bytes = updated_sent,
                    ExchangeStepOutcome::Completed => return Ok(()),
                }
            }
        }
    }
}

#[derive(Debug, Default)]
pub struct TcpTransferClient;

impl TcpTransferClient {
    pub fn new() -> Self {
        Self
    }

    pub fn send_items(
        &self,
        socket_address: SocketAddr,
        sender_identity: &TransferSenderIdentity,
        items: &[OutgoingTransferItem],
        cancel_flag: &Arc<AtomicBool>,
        progress_listener: &dyn TransferProgressListener,
    ) -> Result<(), AirShipError> {
        let prepared = prepare_transfer_package(sender_identity, items)?;
        progress_listener.on_progress(TransferProgressPhase::Connecting);
        if cancel_flag.load(Ordering::SeqCst) {
            return Err(AirShipError::TransferCancelled);
        }

        let mut stream = TcpStream::connect_timeout(
            &socket_address,
            Duration::from_secs(STREAM_IO_TIMEOUT_SECONDS),
        )
        .map_err(|error| AirShipError::NetworkFailure {
            message: format!("Failed connecting to peer socket: {error}"),
        })?;
        configure_stream_timeouts(&stream)?;

        encode_json_frame(WireFrameKind::ManifestOffer, &prepared.manifest)?
            .write_to_stream(&mut stream)?;
        progress_listener.on_progress(TransferProgressPhase::AwaitingApproval);

        let context = TransferExchangeContext {
            items_by_id: &prepared.items_by_id,
            wire_items_by_id: &prepared.wire_items_by_id,
            total_bytes: prepared.total_bytes,
            cancel_flag: cancel_flag.as_ref(),
            progress_listener,
        };

        drive_transfer_exchange(&mut stream, &context)
    }
}

pub struct TcpPackageSender {
    target_address: SocketAddr,
    client: TcpTransferClient,
}

impl TcpPackageSender {
    pub fn new(target_address: SocketAddr) -> Self {
        Self {
            target_address,
            client: TcpTransferClient::new(),
        }
    }

    pub fn send_package_to_address(
        &self,
        socket_address: SocketAddr,
        manifest: &PackageManifest,
        payload_data: &ByteBuffer,
    ) -> Result<u16, AirShipError> {
        let sender_identity = TransferSenderIdentity {
            user_name_id: manifest.sender_identifier().as_str().to_string(),
            display_alias: manifest.sender_identifier().as_str().to_string(),
            fingerprint_hex: "0".repeat(64),
        };
        let items: Vec<OutgoingTransferItem> = manifest
            .items()
            .iter()
            .map(|item| OutgoingTransferItem {
                id: item.item_identifier().to_string(),
                name: item.item_name().to_string(),
                byte_size: payload_data.len() as u64,
                mime_type: item.mime_type().to_string(),
                is_text_snippet: false,
                payload_source: OutgoingPayloadSource::RawBytes(payload_data.as_slice().to_vec()),
            })
            .collect();
        let cancel_flag = Arc::new(AtomicBool::new(false));
        let noop_listener = NoopProgressListener;

        self.client.send_items(
            socket_address,
            &sender_identity,
            &items,
            &cancel_flag,
            &noop_listener,
        )?;
        Ok(202)
    }
}

impl PackageSender for TcpPackageSender {
    fn send_package(
        &self,
        _target_peer: &PeerEntity,
        manifest: &PackageManifest,
        payload_data: &ByteBuffer,
    ) -> Result<u16, AirShipError> {
        self.send_package_to_address(self.target_address, manifest, payload_data)
    }
}
