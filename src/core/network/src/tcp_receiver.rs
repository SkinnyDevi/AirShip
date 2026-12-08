use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufWriter, ErrorKind, Write};
use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::Duration;

use airship_crypto::identity::TlsConfiguration;
use airship_primitives::cryptohash::encode_lowercase_hex;
use airship_primitives::errors::AirShipError;

use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::constants::ACCEPT_POLL_INTERVAL_MS;
use crate::network_interfaces::PackageReceiver;
use crate::tcp_connection::{
    PollFrameOutcome, configure_stream_timeouts, poll_next_frame, send_error_frame_ignoring_io,
    send_rejection_frame_ignoring_io, set_full_read_timeout,
};
use crate::transfer_models::{
    DownloadedItemOutcome, IncomingEventListener, IncomingPackageEvent, IncomingTrustPolicy,
    ManualApprovalTrustPolicy, TransferProgressListener, TransferProgressPhase,
    unique_destination_file_path,
};
use crate::wire_messages::{
    WIRE_CANCELLED_BY_SENDER_MESSAGE, WireItemHeaderPayload, WireItemRequestPayload,
    WireManifestItem, WirePackageManifest, WireStatusPayload, decode_error_message,
    decode_json_payload, encode_json_frame,
};
use crate::wire_protocol::{WireFrame, WireFrameKind};

const BUSY_RECIPIENT_REASON: &str = "Recipient is busy with another transfer";

enum SessionCommand {
    DownloadItems {
        item_ids: Vec<String>,
        progress_listener: Arc<dyn TransferProgressListener>,
        reply_tx: Sender<Result<Vec<DownloadedItemOutcome>, AirShipError>>,
    },
    Finish {
        reply_tx: Sender<Result<(), AirShipError>>,
    },
    Reject {
        reason: String,
        reply_tx: Sender<Result<(), AirShipError>>,
    },
}

struct ActiveSessionHandle {
    package_id: String,
    command_tx: Sender<SessionCommand>,
}

struct TempPartFileGuard {
    path: PathBuf,
    persisted: bool,
}

impl TempPartFileGuard {
    fn create_in(directory: &Path) -> Result<(Self, File), AirShipError> {
        fs::create_dir_all(directory).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed creating downloads directory: {error}"),
        })?;

        let part_name = format!(".airship_part_{}", Uuid::new_v4().simple());
        let path = directory.join(part_name);
        let file = File::create(&path).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed creating temporary download file: {error}"),
        })?;

        Ok((
            Self {
                path,
                persisted: false,
            },
            file,
        ))
    }

    fn persist_to(mut self, destination_path: &Path) -> Result<PathBuf, AirShipError> {
        fs::rename(&self.path, destination_path).map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed moving verified download into place: {error}"),
        })?;

        self.persisted = true;
        Ok(destination_path.to_path_buf())
    }
}

impl Drop for TempPartFileGuard {
    fn drop(&mut self) {
        if !self.persisted {
            let _ = fs::remove_file(&self.path);
        }
    }
}

struct IncomingSessionContext {
    manifest: WirePackageManifest,
    items_by_id: HashMap<String, WireManifestItem>,
    downloaded_ids: HashSet<String>,
    downloads_directory: PathBuf,
    event_listener: Arc<dyn IncomingEventListener>,
}

impl IncomingSessionContext {
    fn new(
        manifest: WirePackageManifest,
        downloads_directory: PathBuf,
        event_listener: Arc<dyn IncomingEventListener>,
    ) -> Self {
        let items_by_id = manifest
            .items
            .iter()
            .map(|item| (item.id.clone(), item.clone()))
            .collect();

        Self {
            manifest,
            items_by_id,
            downloaded_ids: HashSet::new(),
            downloads_directory,
            event_listener,
        }
    }

    fn filter_pending_ids(&self, requested_ids: &[String]) -> Vec<String> {
        requested_ids
            .iter()
            .filter(|id| !self.downloaded_ids.contains(*id))
            .cloned()
            .collect()
    }

    fn all_items_downloaded(&self) -> bool {
        self.downloaded_ids.len() == self.manifest.items.len()
    }

    fn emit_cancelled_by_sender(&self) {
        self.event_listener
            .on_event(IncomingPackageEvent::CancelledBySender {
                package_id: self.manifest.package_id.clone(),
                sender_alias: self.manifest.sender_alias.clone(),
            });
    }
}

fn map_poison_error<T>(_: std::sync::PoisonError<T>) -> AirShipError {
    AirShipError::StorageFailure {
        message: "Receiver state lock poisoned".to_string(),
    }
}

fn read_manifest_offer(stream: &mut TcpStream) -> Result<WirePackageManifest, AirShipError> {
    let first_frame = WireFrame::read_from_stream(stream)?;
    if first_frame.frame_kind() != WireFrameKind::ManifestOffer {
        return Err(AirShipError::InvalidPayload {
            message: "Expected manifest offer frame".to_string(),
        });
    }

    let manifest: WirePackageManifest = decode_json_payload(&first_frame)?;
    if manifest.items.is_empty() {
        return Err(AirShipError::InvalidPayload {
            message: "Incoming manifest has no items".to_string(),
        });
    }

    Ok(manifest)
}

fn send_manifest_status(stream: &mut TcpStream, status_code: u16) -> Result<(), AirShipError> {
    let pending_payload = WireStatusPayload {
        status: status_code,
    };
    let pending_frame = encode_json_frame(WireFrameKind::ManifestPending, &pending_payload)?;
    pending_frame.write_to_stream(stream)
}

fn read_expected_item_header(
    stream: &mut TcpStream,
    expected_item: &WireManifestItem,
) -> Result<WireItemHeaderPayload, AirShipError> {
    let header_frame = WireFrame::read_from_stream(stream)?;
    if header_frame.frame_kind() != WireFrameKind::ItemHeader {
        return Err(AirShipError::TransferFailed {
            message: "Expected item header frame".to_string(),
        });
    }

    let item_header: WireItemHeaderPayload = decode_json_payload(&header_frame)?;
    if item_header.item_id != expected_item.id {
        return Err(AirShipError::TransferFailed {
            message: format!("Item header mismatch for {}", expected_item.name),
        });
    }

    Ok(item_header)
}

fn handle_chunk_stream_frame(
    frame: &WireFrame,
    writer: &mut BufWriter<File>,
    hasher: &mut Sha256,
    item_bytes: &mut u64,
    expected_name: &str,
) -> Result<bool, AirShipError> {
    match frame.frame_kind() {
        WireFrameKind::ItemChunk => {
            writer.write_all(frame.payload_bytes()).map_err(|error| {
                AirShipError::StorageFailure {
                    message: format!("Failed writing received chunk: {error}"),
                }
            })?;

            hasher.update(frame.payload_bytes());
            *item_bytes = item_bytes.saturating_add(frame.payload_bytes().len() as u64);
            Ok(false)
        }
        WireFrameKind::ItemComplete => Ok(true),
        WireFrameKind::TransferError => {
            let message = decode_error_message(frame);
            if message == WIRE_CANCELLED_BY_SENDER_MESSAGE {
                return Err(AirShipError::TransferCancelled);
            }

            Err(AirShipError::TransferFailed { message })
        }
        _ => Err(AirShipError::TransferFailed {
            message: format!("Unexpected frame while receiving {expected_name}"),
        }),
    }
}

fn write_incoming_item_chunks(
    stream: &mut TcpStream,
    writer: &mut BufWriter<File>,
    expected_name: &str,
    initial_bytes: u64,
    requested_total_bytes: u64,
    progress_listener: &dyn TransferProgressListener,
) -> Result<(u64, String), AirShipError> {
    let mut hasher = Sha256::new();
    let mut item_bytes: u64 = 0;

    loop {
        let frame = WireFrame::read_from_stream(stream)?;
        let is_complete =
            handle_chunk_stream_frame(&frame, writer, &mut hasher, &mut item_bytes, expected_name)?;
        let completed_so_far = initial_bytes.saturating_add(item_bytes);
        progress_listener.on_progress(TransferProgressPhase::Transferring {
            completed_bytes: completed_so_far,
            total_bytes: requested_total_bytes.max(completed_so_far),
        });

        if is_complete {
            break;
        }
    }

    writer
        .flush()
        .map_err(|error| AirShipError::StorageFailure {
            message: format!("Failed flushing received item file: {error}"),
        })?;

    Ok((item_bytes, encode_lowercase_hex(&hasher.finalize())))
}

fn validate_received_item(
    stream: &mut TcpStream,
    received_bytes: u64,
    actual_sha256: &str,
    expected_header: &WireItemHeaderPayload,
    item_name: &str,
) -> Result<(), AirShipError> {
    let size_matches = received_bytes == expected_header.byte_size;
    let hash_matches = actual_sha256.eq_ignore_ascii_case(&expected_header.sha256_hex);
    if size_matches && hash_matches {
        return Ok(());
    }

    send_error_frame_ignoring_io(stream, &format!("Checksum mismatch for {item_name}"));
    Err(AirShipError::ChecksumMismatch {
        item_name: item_name.to_string(),
    })
}

fn receive_single_item(
    stream: &mut TcpStream,
    manifest_item: &WireManifestItem,
    downloads_directory: &Path,
    initial_bytes: u64,
    requested_total_bytes: u64,
    progress_listener: &dyn TransferProgressListener,
) -> Result<(DownloadedItemOutcome, u64), AirShipError> {
    let item_header = read_expected_item_header(stream, manifest_item)?;
    let (guard, file) = TempPartFileGuard::create_in(downloads_directory)?;
    let mut writer = BufWriter::new(file);

    let (received_bytes, actual_sha256) = write_incoming_item_chunks(
        stream,
        &mut writer,
        &manifest_item.name,
        initial_bytes,
        requested_total_bytes,
        progress_listener,
    )?;
    drop(writer);

    validate_received_item(
        stream,
        received_bytes,
        &actual_sha256,
        &item_header,
        &manifest_item.name,
    )?;

    let destination = unique_destination_file_path(downloads_directory, &manifest_item.name);
    let saved_path = guard.persist_to(&destination)?;
    let text_content = if manifest_item.is_text_snippet {
        fs::read_to_string(&saved_path).ok()
    } else {
        None
    };

    Ok((
        DownloadedItemOutcome {
            item_id: manifest_item.id.clone(),
            saved_file_path: Some(saved_path),
            text_content,
        },
        received_bytes,
    ))
}

fn execute_download_command(
    stream: &mut TcpStream,
    context: &mut IncomingSessionContext,
    item_ids: &[String],
    progress_listener: &dyn TransferProgressListener,
) -> Result<Vec<DownloadedItemOutcome>, AirShipError> {
    let pending_ids = context.filter_pending_ids(item_ids);
    if pending_ids.is_empty() {
        return Ok(Vec::new());
    }

    let requested_total_bytes = sum_requested_bytes(&pending_ids, &context.items_by_id);
    set_full_read_timeout(stream)?;

    let request_payload = WireItemRequestPayload {
        item_ids: pending_ids.clone(),
    };
    encode_json_frame(WireFrameKind::RequestItems, &request_payload)?.write_to_stream(stream)?;

    let mut outcomes = Vec::with_capacity(pending_ids.len());
    let mut cumulative_bytes: u64 = 0;
    for item_id in &pending_ids {
        let manifest_item = context.items_by_id.get(item_id).cloned().ok_or_else(|| {
            AirShipError::InvalidPayload {
                message: format!("Unknown item requested: {item_id}"),
            }
        })?;
        let (outcome, received_bytes) = receive_single_item(
            stream,
            &manifest_item,
            &context.downloads_directory,
            cumulative_bytes,
            requested_total_bytes,
            progress_listener,
        )?;

        cumulative_bytes = cumulative_bytes.saturating_add(received_bytes);
        context.downloaded_ids.insert(manifest_item.id);
        outcomes.push(outcome);
    }

    progress_listener.on_progress(TransferProgressPhase::Completed);
    Ok(outcomes)
}

fn sum_requested_bytes(
    pending_ids: &[String],
    items_by_id: &HashMap<String, WireManifestItem>,
) -> u64 {
    pending_ids
        .iter()
        .filter_map(|id| items_by_id.get(id))
        .map(|item| item.byte_size)
        .sum()
}

fn handle_session_command(
    stream: &mut TcpStream,
    context: &mut IncomingSessionContext,
    command: SessionCommand,
) -> bool {
    match command {
        SessionCommand::DownloadItems {
            item_ids,
            progress_listener,
            reply_tx,
        } => {
            let outcome =
                execute_download_command(stream, context, &item_ids, progress_listener.as_ref());
            let should_finish = outcome.is_ok() && context.all_items_downloaded();
            let _ = reply_tx.send(outcome);

            if should_finish {
                if let Ok(frame) = WireFrame::new(WireFrameKind::TransferComplete, Vec::new()) {
                    let _ = frame.write_to_stream(stream);
                }

                return false;
            }

            true
        }
        SessionCommand::Finish { reply_tx } => {
            let result = WireFrame::new(WireFrameKind::TransferComplete, Vec::new())
                .and_then(|frame| frame.write_to_stream(stream));
            let _ = reply_tx.send(result);

            false
        }
        SessionCommand::Reject { reason, reply_tx } => {
            send_rejection_frame_ignoring_io(stream, &reason);
            let _ = reply_tx.send(Ok(()));

            false
        }
    }
}

fn run_session_loop(
    stream: &mut TcpStream,
    context: &mut IncomingSessionContext,
    command_rx: &Receiver<SessionCommand>,
    is_listening: &AtomicBool,
) {
    while is_listening.load(Ordering::SeqCst) {
        match command_rx.try_recv() {
            Ok(command) => {
                if !handle_session_command(stream, context, command) {
                    return;
                }
                continue;
            }
            Err(TryRecvError::Disconnected) => return,
            Err(TryRecvError::Empty) => {}
        }

        match poll_next_frame(stream) {
            Ok(PollFrameOutcome::Timeout) => continue,
            Ok(PollFrameOutcome::Eof) | Err(_) => {
                context.emit_cancelled_by_sender();
                return;
            }
            Ok(PollFrameOutcome::Frame(frame)) => {
                if matches!(
                    frame.frame_kind(),
                    WireFrameKind::TransferError | WireFrameKind::TransferRejected
                ) {
                    context.emit_cancelled_by_sender();
                    return;
                }
            }
        }
    }
}

fn clear_active_session_if_matching(
    active_session: &Arc<Mutex<Option<ActiveSessionHandle>>>,
    package_id: &str,
) {
    if let Ok(mut guard) = active_session.lock()
        && let Some(existing) = guard.as_ref()
        && existing.package_id == package_id
    {
        *guard = None;
    }
}

fn try_register_active_session(
    active_session: &Arc<Mutex<Option<ActiveSessionHandle>>>,
    package_id: &str,
    command_tx: Sender<SessionCommand>,
) -> bool {
    let Ok(mut guard) = active_session.lock() else {
        return false;
    };

    if guard.is_some() {
        return false;
    }

    *guard = Some(ActiveSessionHandle {
        package_id: package_id.to_string(),
        command_tx,
    });
    true
}

fn run_incoming_connection(
    mut stream: TcpStream,
    downloads_directory: PathBuf,
    event_listener: Arc<dyn IncomingEventListener>,
    trust_policy: Arc<dyn IncomingTrustPolicy>,
    active_session: Arc<Mutex<Option<ActiveSessionHandle>>>,
    is_listening: Arc<AtomicBool>,
) {
    if configure_stream_timeouts(&stream).is_err() {
        return;
    }

    let Ok(manifest) = read_manifest_offer(&mut stream) else {
        return;
    };
    let status_code =
        trust_policy.evaluate_sender(&manifest.sender_id, &manifest.sender_fingerprint);
    if send_manifest_status(&mut stream, status_code).is_err() {
        return;
    }

    let (command_tx, command_rx) = mpsc::channel();
    if !try_register_active_session(&active_session, &manifest.package_id, command_tx) {
        send_rejection_frame_ignoring_io(&mut stream, BUSY_RECIPIENT_REASON);
        return;
    }

    let package_id = manifest.package_id.clone();
    event_listener.on_event(IncomingPackageEvent::OfferReceived(manifest.clone()));
    let mut context = IncomingSessionContext::new(manifest, downloads_directory, event_listener);
    run_session_loop(&mut stream, &mut context, &command_rx, &is_listening);
    clear_active_session_if_matching(&active_session, &package_id);
}

pub struct TcpPackageReceiver {
    downloads_directory: PathBuf,
    event_listener: Arc<dyn IncomingEventListener>,
    trust_policy: Arc<dyn IncomingTrustPolicy>,
    is_listening: Arc<AtomicBool>,
    bound_port: Arc<Mutex<Option<u16>>>,
    active_session: Arc<Mutex<Option<ActiveSessionHandle>>>,
    worker_handle: Mutex<Option<JoinHandle<()>>>,
}

impl TcpPackageReceiver {
    pub fn new(
        downloads_directory: PathBuf,
        event_listener: Arc<dyn IncomingEventListener>,
    ) -> Self {
        Self::with_trust_policy(
            downloads_directory,
            event_listener,
            Arc::new(ManualApprovalTrustPolicy),
        )
    }

    pub fn with_trust_policy(
        downloads_directory: PathBuf,
        event_listener: Arc<dyn IncomingEventListener>,
        trust_policy: Arc<dyn IncomingTrustPolicy>,
    ) -> Self {
        Self {
            downloads_directory,
            event_listener,
            trust_policy,
            is_listening: Arc::new(AtomicBool::new(false)),
            bound_port: Arc::new(Mutex::new(None)),
            active_session: Arc::new(Mutex::new(None)),
            worker_handle: Mutex::new(None),
        }
    }

    pub fn bind_socket_address(&self, socket_address: SocketAddr) -> Result<u16, AirShipError> {
        self.stop_listening()?;
        let listener =
            TcpListener::bind(socket_address).map_err(|error| AirShipError::NetworkFailure {
                message: format!("Failed binding TCP listener: {error}"),
            })?;
        listener
            .set_nonblocking(true)
            .map_err(|error| AirShipError::NetworkFailure {
                message: format!("Failed setting listener nonblocking: {error}"),
            })?;

        let assigned_port = listener
            .local_addr()
            .map_err(|error| AirShipError::NetworkFailure {
                message: format!("Failed reading local listener address: {error}"),
            })?
            .port();

        self.store_bound_port(Some(assigned_port))?;
        self.is_listening.store(true, Ordering::SeqCst);
        self.spawn_accept_loop(listener)?;

        Ok(assigned_port)
    }

    pub fn bound_port(&self) -> Result<Option<u16>, AirShipError> {
        let guard = self.bound_port.lock().map_err(map_poison_error)?;
        Ok(*guard)
    }

    pub fn is_listening(&self) -> bool {
        self.is_listening.load(Ordering::SeqCst)
    }

    pub fn download_incoming_items(
        &self,
        package_id: &str,
        item_ids: &[String],
        progress_listener: Arc<dyn TransferProgressListener>,
    ) -> Result<Vec<DownloadedItemOutcome>, AirShipError> {
        let command_tx = self.command_sender_for_package(package_id)?;
        let (reply_tx, reply_rx) = mpsc::channel();
        command_tx
            .send(SessionCommand::DownloadItems {
                item_ids: item_ids.to_vec(),
                progress_listener,
                reply_tx,
            })
            .map_err(|_| AirShipError::TransferFailed {
                message: "Incoming package session is closed".to_string(),
            })?;

        reply_rx.recv().map_err(|_| AirShipError::TransferFailed {
            message: "Incoming package session terminated".to_string(),
        })?
    }

    pub fn finish_incoming_package(&self, package_id: &str) -> Result<(), AirShipError> {
        let Ok(command_tx) = self.command_sender_for_package(package_id) else {
            return Ok(());
        };

        let (reply_tx, reply_rx) = mpsc::channel();
        if command_tx.send(SessionCommand::Finish { reply_tx }).is_ok() {
            let _ = reply_rx.recv();
        }

        Ok(())
    }

    pub fn reject_incoming_package(
        &self,
        package_id: &str,
        reason: &str,
    ) -> Result<(), AirShipError> {
        let Ok(command_tx) = self.command_sender_for_package(package_id) else {
            return Ok(());
        };
        let (reply_tx, reply_rx) = mpsc::channel();
        let command = SessionCommand::Reject {
            reason: reason.to_string(),
            reply_tx,
        };

        if command_tx.send(command).is_ok() {
            let _ = reply_rx.recv();
        }

        Ok(())
    }

    fn command_sender_for_package(
        &self,
        package_id: &str,
    ) -> Result<Sender<SessionCommand>, AirShipError> {
        let guard = self.active_session.lock().map_err(map_poison_error)?;
        let active = guard.as_ref().ok_or_else(|| AirShipError::TransferFailed {
            message: "Incoming package session is no longer active".to_string(),
        })?;

        if active.package_id != package_id {
            return Err(AirShipError::TransferFailed {
                message: "Incoming package session is no longer active".to_string(),
            });
        }

        Ok(active.command_tx.clone())
    }

    fn store_bound_port(&self, port: Option<u16>) -> Result<(), AirShipError> {
        let mut guard = self.bound_port.lock().map_err(map_poison_error)?;
        *guard = port;
        Ok(())
    }

    fn spawn_accept_loop(&self, listener: TcpListener) -> Result<(), AirShipError> {
        let active_flag = Arc::clone(&self.is_listening);
        let downloads_dir = self.downloads_directory.clone();
        let event_listener = Arc::clone(&self.event_listener);
        let trust_policy = Arc::clone(&self.trust_policy);
        let active_session = Arc::clone(&self.active_session);

        let handle = thread::spawn(move || {
            while active_flag.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((stream, _)) => {
                        let dir_clone = downloads_dir.clone();
                        let listener_clone = Arc::clone(&event_listener);
                        let policy_clone = Arc::clone(&trust_policy);
                        let session_clone = Arc::clone(&active_session);
                        let flag_clone = Arc::clone(&active_flag);
                        thread::spawn(move || {
                            run_incoming_connection(
                                stream,
                                dir_clone,
                                listener_clone,
                                policy_clone,
                                session_clone,
                                flag_clone,
                            );
                        });
                    }
                    Err(error) if error.kind() == ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(ACCEPT_POLL_INTERVAL_MS));
                    }
                    Err(_) => break,
                }
            }
        });

        let mut guard = self.worker_handle.lock().map_err(map_poison_error)?;
        *guard = Some(handle);
        Ok(())
    }
}

impl PackageReceiver for TcpPackageReceiver {
    fn bind_and_listen(
        &self,
        port: u16,
        _tls_config: &TlsConfiguration,
    ) -> Result<(), AirShipError> {
        let socket_address = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port);
        let _assigned_port = self.bind_socket_address(socket_address)?;
        Ok(())
    }

    fn stop_listening(&self) -> Result<(), AirShipError> {
        self.is_listening.store(false, Ordering::SeqCst);
        if let Ok(mut session_guard) = self.active_session.lock() {
            *session_guard = None;
        }
        let mut guard = self.worker_handle.lock().map_err(map_poison_error)?;

        if let Some(handle) = guard.take() {
            let _ = handle.join();
        }

        self.store_bound_port(None)
    }
}
