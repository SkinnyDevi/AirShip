//! Networking primitives, mDNS discovery, UDP fallback beacons, and peer stream abstractions.

pub mod constants;
pub mod discover_service_info;
pub mod mock;
pub mod network_interfaces;
pub mod tcp_receiver;
pub mod tcp_transfer;
pub mod transfer_models;
pub mod wire_messages;
pub mod wire_protocol;

mod tcp_connection;

// -----------------------------------------------------------------------------
// Unit Tests
// -----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use std::io::Cursor;
    use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpListener, TcpStream};
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex, mpsc};
    use std::thread;
    use std::time::Duration;

    use airship_domain::{
        constants::{PayloadKind, TrustLevel},
        manifest::{PackageManifest, PackageManifestItem},
        peer_entity::PeerEntity,
    };
    use airship_primitives::{
        bytebuffer::ByteBuffer, cryptohash::CryptoHash, errors::AirShipError, peer::PeerId,
    };

    use crate::tcp_receiver::TcpPackageReceiver;
    use crate::tcp_transfer::TcpTransferClient;
    use crate::transfer_models::{
        IncomingEventListener, IncomingPackageEvent, NoopProgressListener, OutgoingPayloadSource,
        OutgoingTransferItem, PayloadByteStream, PayloadByteStreamProvider,
        TransferProgressListener, TransferProgressPhase, TransferSenderIdentity,
    };
    use crate::wire_messages::{
        WireErrorPayload, WireItemCompletePayload, WireItemHeaderPayload, WireItemRequestPayload,
        WireManifestItem, WirePackageManifest, WireReasonPayload, WireStatusPayload,
        decode_json_payload, encode_json_frame,
    };
    use crate::{
        constants::{DEFAULT_STREAM_PORT, MAX_WIRE_FRAME_PAYLOAD_BYTES},
        discover_service_info::DiscoveredServiceInfo,
        mock::{MockMdnsAdvertiser, MockPackageSender},
        network_interfaces::{MdnsAdvertiser, PackageReceiver, PackageSender},
        wire_protocol::{WireFrame, WireFrameKind},
    };

    struct RecordingEventListener {
        event_tx: mpsc::Sender<IncomingPackageEvent>,
    }

    impl IncomingEventListener for RecordingEventListener {
        fn on_event(&self, event: IncomingPackageEvent) {
            let _ = self.event_tx.send(event);
        }
    }

    struct RecordingProgressListener {
        phases: Mutex<Vec<TransferProgressPhase>>,
    }

    impl RecordingProgressListener {
        fn new() -> Self {
            Self {
                phases: Mutex::new(Vec::new()),
            }
        }
    }

    impl TransferProgressListener for RecordingProgressListener {
        fn on_progress(&self, phase: TransferProgressPhase) {
            if let Ok(mut guard) = self.phases.lock() {
                guard.push(phase);
            }
        }
    }

    fn temp_test_directory(label: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "airship_net_test_{label}_{}_{}",
            std::process::id(),
            uuid::Uuid::new_v4().simple()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("temp test dir creation should succeed");
        dir
    }

    #[test]
    fn test_advertiser_lifecycle() -> Result<(), AirShipError> {
        let advertiser = MockMdnsAdvertiser::new();
        assert!(!advertiser.is_advertising());

        let peer_id = PeerId::new("USER_NODE_1".to_string())?;
        let fingerprint = CryptoHash::from_hex("d".repeat(64))?;
        let info = DiscoveredServiceInfo::new(
            peer_id,
            "Node 1".to_string(),
            DEFAULT_STREAM_PORT,
            fingerprint,
            "1.0".to_string(),
        );

        advertiser.start_advertising(&info)?;
        assert!(advertiser.is_advertising());

        advertiser.stop_advertising()?;
        assert!(!advertiser.is_advertising());
        Ok(())
    }

    #[test]
    fn test_mock_package_sender() -> Result<(), AirShipError> {
        let sender = MockPackageSender::new();
        let peer_id = PeerId::new("USER_NODE_2".to_string())?;
        let fingerprint = CryptoHash::from_hex("e".repeat(64))?;
        let trusted_peer = PeerEntity::new(
            peer_id.clone(),
            "Trusted Node".to_string(),
            fingerprint.clone(),
            TrustLevel::TrustedAutoDownload,
        );
        let untrusted_peer = PeerEntity::new(
            peer_id,
            "Untrusted Node".to_string(),
            fingerprint,
            TrustLevel::UntrustedPrompt,
        );

        let manifest = PackageManifest::new(
            "pkg_1".to_string(),
            trusted_peer.peer_identifier().clone(),
            vec![PackageManifestItem::new(
                "item_1".to_string(),
                "file.txt".to_string(),
                10,
                "text/plain".to_string(),
                PayloadKind::Text,
                CryptoHash::from_hex("f".repeat(64))?,
            )],
        )?;
        let payload = ByteBuffer::new(vec![1, 2, 3]);

        let trusted_status = sender.send_package(&trusted_peer, &manifest, &payload)?;
        assert_eq!(trusted_status, 200);

        let untrusted_status = sender.send_package(&untrusted_peer, &manifest, &payload)?;
        assert_eq!(untrusted_status, 202);
        Ok(())
    }

    #[test]
    fn test_wire_frame_roundtrip_and_validation() -> Result<(), AirShipError> {
        let frame = WireFrame::new(WireFrameKind::ItemChunk, b"hello-wire-frame".to_vec())?;
        let mut cursor = Cursor::new(Vec::new());
        frame.write_to_stream(&mut cursor)?;
        cursor.set_position(0);

        let decoded = WireFrame::read_from_stream(&mut cursor)?;
        assert_eq!(decoded, frame);

        let oversized_result = WireFrame::new(
            WireFrameKind::ItemChunk,
            vec![0u8; (MAX_WIRE_FRAME_PAYLOAD_BYTES as usize) + 1],
        );
        assert!(oversized_result.is_err());

        let unknown_kind = WireFrameKind::try_from(0xFE);
        assert!(unknown_kind.is_err());
        Ok(())
    }

    #[test]
    fn test_json_wire_messages_match_camelcase_schema() -> Result<(), AirShipError> {
        let manifest = WirePackageManifest {
            package_id: "pkg_1".to_string(),
            sender_id: "USER_AABBCCDD".to_string(),
            sender_alias: "Alice Phone".to_string(),
            sender_fingerprint: "a".repeat(64),
            items: vec![WireManifestItem {
                id: "item_1".to_string(),
                name: "note.txt".to_string(),
                byte_size: 42,
                mime_type: "text/plain".to_string(),
                is_text_snippet: true,
                sha256_hex: "b".repeat(64),
            }],
        };
        let offer_frame = encode_json_frame(WireFrameKind::ManifestOffer, &manifest)?;
        let offer_json = String::from_utf8_lossy(offer_frame.payload_bytes());
        assert!(offer_json.contains("\"packageId\""));
        assert!(offer_json.contains("\"senderAlias\""));
        assert!(offer_json.contains("\"byteSize\""));
        assert!(offer_json.contains("\"isTextSnippet\""));
        assert!(offer_json.contains("\"sha256Hex\""));
        assert_eq!(
            decode_json_payload::<WirePackageManifest>(&offer_frame)?,
            manifest
        );

        let pending_frame = encode_json_frame(
            WireFrameKind::ManifestPending,
            &WireStatusPayload { status: 202 },
        )?;
        assert_eq!(
            decode_json_payload::<WireStatusPayload>(&pending_frame)?.status,
            202
        );

        let request_frame = encode_json_frame(
            WireFrameKind::RequestItems,
            &WireItemRequestPayload {
                item_ids: vec!["item_1".to_string()],
            },
        )?;
        assert!(String::from_utf8_lossy(request_frame.payload_bytes()).contains("\"itemIds\""));

        let header_frame = encode_json_frame(
            WireFrameKind::ItemHeader,
            &WireItemHeaderPayload {
                item_id: "item_1".to_string(),
                byte_size: 42,
                sha256_hex: "b".repeat(64),
            },
        )?;
        assert!(String::from_utf8_lossy(header_frame.payload_bytes()).contains("\"itemId\""));

        let done_frame = encode_json_frame(
            WireFrameKind::ItemComplete,
            &WireItemCompletePayload {
                item_id: "item_1".to_string(),
            },
        )?;
        assert_eq!(
            decode_json_payload::<WireItemCompletePayload>(&done_frame)?.item_id,
            "item_1"
        );

        let reject_frame = encode_json_frame(
            WireFrameKind::TransferRejected,
            &WireReasonPayload {
                reason: "No thanks".to_string(),
            },
        )?;
        assert_eq!(
            decode_json_payload::<WireReasonPayload>(&reject_frame)?.reason,
            "No thanks"
        );

        let error_frame = encode_json_frame(
            WireFrameKind::TransferError,
            &WireErrorPayload {
                message: "Boom".to_string(),
            },
        )?;
        assert_eq!(
            decode_json_payload::<WireErrorPayload>(&error_frame)?.message,
            "Boom"
        );
        Ok(())
    }

    #[test]
    fn test_loopback_selective_download_text_and_file() -> Result<(), AirShipError> {
        let source_dir = temp_test_directory("src");
        let downloads_dir = temp_test_directory("dst");
        let binary_path = source_dir.join("archive.bin");
        let binary_bytes = vec![0x5Au8; 150_000];
        std::fs::write(&binary_path, &binary_bytes).expect("source file write should succeed");

        let (event_tx, event_rx) = mpsc::channel();
        let listener = Arc::new(RecordingEventListener { event_tx });
        let receiver = Arc::new(TcpPackageReceiver::new(downloads_dir.clone(), listener));
        let port =
            receiver.bind_socket_address(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))?;

        let sender_identity = TransferSenderIdentity {
            user_name_id: "USER_SENDER01".to_string(),
            display_alias: "Sender Mac".to_string(),
            fingerprint_hex: "a".repeat(64),
        };
        let items = vec![
            OutgoingTransferItem {
                id: "item_file".to_string(),
                name: "archive.bin".to_string(),
                byte_size: binary_bytes.len() as u64,
                mime_type: "application/octet-stream".to_string(),
                is_text_snippet: false,
                payload_source: OutgoingPayloadSource::FilePath(binary_path),
            },
            OutgoingTransferItem {
                id: "item_text".to_string(),
                name: "greeting.txt".to_string(),
                byte_size: 13,
                mime_type: "text/plain".to_string(),
                is_text_snippet: true,
                payload_source: OutgoingPayloadSource::TextContent("Hello AirShip".to_string()),
            },
        ];

        let cancel_flag = Arc::new(AtomicBool::new(false));
        let sender_progress = Arc::new(RecordingProgressListener::new());
        let sender_progress_clone = Arc::clone(&sender_progress);
        let cancel_clone = Arc::clone(&cancel_flag);
        let sender_handle = thread::spawn(move || {
            let client = TcpTransferClient::new();
            client.send_items(
                SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port),
                &sender_identity,
                &items,
                &cancel_clone,
                sender_progress_clone.as_ref(),
            )
        });

        let event = event_rx
            .recv_timeout(Duration::from_secs(5))
            .expect("receiver should emit offer event");
        let offer = match event {
            IncomingPackageEvent::OfferReceived(manifest) => manifest,
            other => panic!("Unexpected incoming event: {other:?}"),
        };
        assert_eq!(offer.items.len(), 2);

        let receiver_progress = Arc::new(NoopProgressListener);
        let first_batch = receiver.download_incoming_items(
            &offer.package_id,
            &["item_text".to_string()],
            receiver_progress.clone(),
        )?;
        assert_eq!(first_batch.len(), 1);
        assert_eq!(
            first_batch[0].text_content.as_deref(),
            Some("Hello AirShip")
        );

        let second_batch = receiver.download_incoming_items(
            &offer.package_id,
            &["item_file".to_string()],
            receiver_progress,
        )?;
        assert_eq!(second_batch.len(), 1);
        let saved_path = second_batch[0]
            .saved_file_path
            .as_ref()
            .expect("saved file path should be present");
        let saved_bytes = std::fs::read(saved_path).expect("saved file should be readable");
        assert_eq!(saved_bytes, binary_bytes);

        let sender_result = sender_handle.join().expect("sender thread should join");
        assert_eq!(sender_result, Ok(()));
        let recorded_phases = sender_progress.phases.lock().expect("lock should succeed");
        assert!(recorded_phases.contains(&TransferProgressPhase::Completed));

        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&source_dir);
        let _ = std::fs::remove_dir_all(&downloads_dir);
        Ok(())
    }

    #[test]
    fn test_loopback_rejection_and_sender_cancellation() -> Result<(), AirShipError> {
        let downloads_dir = temp_test_directory("reject_cancel");
        let (event_tx, event_rx) = mpsc::channel();
        let listener = Arc::new(RecordingEventListener { event_tx });
        let receiver = Arc::new(TcpPackageReceiver::new(downloads_dir.clone(), listener));
        let port =
            receiver.bind_socket_address(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))?;

        let sender_identity = TransferSenderIdentity {
            user_name_id: "USER_SENDER02".to_string(),
            display_alias: "Sender iPad".to_string(),
            fingerprint_hex: "b".repeat(64),
        };
        let items = vec![OutgoingTransferItem {
            id: "item_1".to_string(),
            name: "note.txt".to_string(),
            byte_size: 4,
            mime_type: "text/plain".to_string(),
            is_text_snippet: true,
            payload_source: OutgoingPayloadSource::TextContent("ping".to_string()),
        }];

        // 1. Test receiver rejection
        let cancel_flag = Arc::new(AtomicBool::new(false));
        let cancel_clone = Arc::clone(&cancel_flag);
        let id_clone = sender_identity.clone();
        let items_clone = items.clone();
        let reject_sender = thread::spawn(move || {
            TcpTransferClient::new().send_items(
                SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port),
                &id_clone,
                &items_clone,
                &cancel_clone,
                &NoopProgressListener,
            )
        });

        let offer_one = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(IncomingPackageEvent::OfferReceived(manifest)) => manifest,
            other => panic!("Expected offer, got {other:?}"),
        };
        receiver.reject_incoming_package(&offer_one.package_id, "Busy right now")?;
        let reject_outcome = reject_sender.join().expect("reject sender should join");
        assert_eq!(
            reject_outcome,
            Err(AirShipError::TransferRejected {
                reason: "Busy right now".to_string()
            })
        );

        // 2. Test sender cancellation while awaiting approval
        let cancel_flag_two = Arc::new(AtomicBool::new(false));
        let cancel_two_clone = Arc::clone(&cancel_flag_two);
        let cancel_sender = thread::spawn(move || {
            TcpTransferClient::new().send_items(
                SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port),
                &sender_identity,
                &items,
                &cancel_two_clone,
                &NoopProgressListener,
            )
        });

        let offer_two = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(IncomingPackageEvent::OfferReceived(manifest)) => manifest,
            other => panic!("Expected second offer, got {other:?}"),
        };
        cancel_flag_two.store(true, Ordering::SeqCst);

        let cancel_outcome = cancel_sender.join().expect("cancel sender should join");
        assert_eq!(cancel_outcome, Err(AirShipError::TransferCancelled));

        let cancelled_event = event_rx
            .recv_timeout(Duration::from_secs(5))
            .expect("receiver should emit CancelledBySender");
        assert_eq!(
            cancelled_event,
            IncomingPackageEvent::CancelledBySender {
                package_id: offer_two.package_id,
                sender_alias: "Sender iPad".to_string(),
            }
        );

        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&downloads_dir);
        Ok(())
    }

    #[test]
    fn test_receiver_rejects_checksum_mismatch() -> Result<(), AirShipError> {
        let downloads_dir = temp_test_directory("checksum");
        let (event_tx, event_rx) = mpsc::channel();
        let listener = Arc::new(RecordingEventListener { event_tx });
        let receiver = Arc::new(TcpPackageReceiver::new(downloads_dir.clone(), listener));
        let port =
            receiver.bind_socket_address(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))?;

        let raw_sender = thread::spawn(move || {
            let mut stream =
                TcpStream::connect(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port))
                    .expect("connect should succeed");
            let manifest = WirePackageManifest {
                package_id: "pkg_bad_hash".to_string(),
                sender_id: "USER_BAD".to_string(),
                sender_alias: "Bad Sender".to_string(),
                sender_fingerprint: "c".repeat(64),
                items: vec![WireManifestItem {
                    id: "item_bad".to_string(),
                    name: "bad.txt".to_string(),
                    byte_size: 5,
                    mime_type: "text/plain".to_string(),
                    is_text_snippet: false,
                    sha256_hex: "0".repeat(64),
                }],
            };
            encode_json_frame(WireFrameKind::ManifestOffer, &manifest)
                .expect("encode offer")
                .write_to_stream(&mut stream)
                .expect("write offer");
            let _pending = WireFrame::read_from_stream(&mut stream).expect("read pending");
            let _request = WireFrame::read_from_stream(&mut stream).expect("read request");
            encode_json_frame(
                WireFrameKind::ItemHeader,
                &WireItemHeaderPayload {
                    item_id: "item_bad".to_string(),
                    byte_size: 5,
                    sha256_hex: "0".repeat(64),
                },
            )
            .expect("encode header")
            .write_to_stream(&mut stream)
            .expect("write header");
            WireFrame::new(WireFrameKind::ItemChunk, b"hello".to_vec())
                .expect("chunk")
                .write_to_stream(&mut stream)
                .expect("write chunk");
            encode_json_frame(
                WireFrameKind::ItemComplete,
                &WireItemCompletePayload {
                    item_id: "item_bad".to_string(),
                },
            )
            .expect("encode done")
            .write_to_stream(&mut stream)
            .expect("write done");
            let err_frame = WireFrame::read_from_stream(&mut stream).expect("read error frame");
            assert_eq!(err_frame.frame_kind(), WireFrameKind::TransferError);
        });

        let offer = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(IncomingPackageEvent::OfferReceived(manifest)) => manifest,
            other => panic!("Expected offer, got {other:?}"),
        };
        let download_result = receiver.download_incoming_items(
            &offer.package_id,
            &["item_bad".to_string()],
            Arc::new(NoopProgressListener),
        );
        assert_eq!(
            download_result,
            Err(AirShipError::ChecksumMismatch {
                item_name: "bad.txt".to_string()
            })
        );
        raw_sender.join().expect("raw sender thread should join");
        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&downloads_dir);
        let _ = TcpListener::bind("127.0.0.1:0");
        Ok(())
    }

    struct InMemoryPayloadStream {
        bytes: Vec<u8>,
        offset: usize,
    }

    impl PayloadByteStream for InMemoryPayloadStream {
        fn read_chunk(&mut self, max_bytes: usize) -> Result<Vec<u8>, AirShipError> {
            if self.offset >= self.bytes.len() {
                return Ok(Vec::new());
            }
            let end = (self.offset + max_bytes).min(self.bytes.len());
            let slice = self.bytes[self.offset..end].to_vec();
            self.offset = end;
            Ok(slice)
        }
    }

    struct InMemoryStreamProvider {
        payload: Vec<u8>,
    }

    impl PayloadByteStreamProvider for InMemoryStreamProvider {
        fn open_stream(&self) -> Result<Box<dyn PayloadByteStream>, AirShipError> {
            Ok(Box::new(InMemoryPayloadStream {
                bytes: self.payload.clone(),
                offset: 0,
            }))
        }
    }

    #[test]
    fn test_loopback_raw_bytes_and_stream_provider_transfer() -> Result<(), AirShipError> {
        let downloads_dir = temp_test_directory("stream_provider");
        let (event_tx, event_rx) = mpsc::channel();
        let listener = Arc::new(RecordingEventListener { event_tx });
        let receiver = Arc::new(TcpPackageReceiver::new(downloads_dir.clone(), listener));
        let port =
            receiver.bind_socket_address(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))?;

        let raw_payload = b"small-raw-bytes-payload".to_vec();
        let streamed_payload = vec![0x3Cu8; 140_000];
        let provider = Arc::new(InMemoryStreamProvider {
            payload: streamed_payload.clone(),
        });

        let sender_identity = TransferSenderIdentity {
            user_name_id: "USER_ANDROID01".to_string(),
            display_alias: "Pixel 9".to_string(),
            fingerprint_hex: "d".repeat(64),
        };
        let items = vec![
            OutgoingTransferItem {
                id: "item_raw".to_string(),
                name: "raw.bin".to_string(),
                byte_size: raw_payload.len() as u64,
                mime_type: "application/octet-stream".to_string(),
                is_text_snippet: false,
                payload_source: OutgoingPayloadSource::RawBytes(raw_payload.clone()),
            },
            OutgoingTransferItem {
                id: "item_stream".to_string(),
                name: "video.bin".to_string(),
                byte_size: streamed_payload.len() as u64,
                mime_type: "application/octet-stream".to_string(),
                is_text_snippet: false,
                payload_source: OutgoingPayloadSource::StreamProvider(provider),
            },
        ];

        let cancel_flag = Arc::new(AtomicBool::new(false));
        let cancel_clone = Arc::clone(&cancel_flag);
        let sender_handle = thread::spawn(move || {
            TcpTransferClient::new().send_items(
                SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port),
                &sender_identity,
                &items,
                &cancel_clone,
                &NoopProgressListener,
            )
        });

        let offer = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(IncomingPackageEvent::OfferReceived(manifest)) => manifest,
            other => panic!("Expected offer, got {other:?}"),
        };
        assert_eq!(offer.items.len(), 2);

        let downloaded = receiver.download_incoming_items(
            &offer.package_id,
            &["item_raw".to_string(), "item_stream".to_string()],
            Arc::new(NoopProgressListener),
        )?;
        assert_eq!(downloaded.len(), 2);
        let raw_saved = downloaded[0]
            .saved_file_path
            .as_ref()
            .expect("raw file path expected");
        let stream_saved = downloaded[1]
            .saved_file_path
            .as_ref()
            .expect("stream file path expected");
        assert_eq!(std::fs::read(raw_saved).expect("read raw"), raw_payload);
        assert_eq!(
            std::fs::read(stream_saved).expect("read stream"),
            streamed_payload
        );

        let send_result = sender_handle.join().expect("sender thread should join");
        assert_eq!(send_result, Ok(()));

        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&downloads_dir);
        Ok(())
    }
}
