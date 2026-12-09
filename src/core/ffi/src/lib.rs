//! Thin UniFFI boundary exposing thread-safe controllers and callbacks to Swift and Kotlin.

uniffi::setup_scaffolding!();

pub mod controller;
pub mod data_models;

// -----------------------------------------------------------------------------
// 3. Unit Tests
// -----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use std::path::PathBuf;
    use std::sync::{Arc, Mutex, mpsc};
    use std::thread;
    use std::time::Duration;

    use crate::controller::AirShipCoreController;
    use crate::data_models::{
        FfiAirShipError, FfiIncomingEventCallback, FfiIncomingPackageEvent,
        FfiOutgoingPayloadSource, FfiOutgoingTransferItem, FfiPayloadByteStream,
        FfiPayloadByteStreamProvider, FfiTransferDecision, FfiTransferProgressCallback,
        FfiTransferProgressPhase,
    };

    struct TestIncomingEventCallback {
        event_tx: mpsc::Sender<FfiIncomingPackageEvent>,
    }

    impl FfiIncomingEventCallback for TestIncomingEventCallback {
        fn on_event(&self, event: FfiIncomingPackageEvent) {
            let _ = self.event_tx.send(event);
        }
    }

    struct TestProgressCallback {
        phases: Arc<Mutex<Vec<FfiTransferProgressPhase>>>,
    }

    impl FfiTransferProgressCallback for TestProgressCallback {
        fn on_progress(&self, phase: FfiTransferProgressPhase) {
            if let Ok(mut guard) = self.phases.lock() {
                guard.push(phase);
            }
        }
    }

    fn unique_test_dir(label: &str) -> PathBuf {
        let path = std::env::temp_dir().join(format!(
            "airship_ffi_test_{label}_{}_{}",
            std::process::id(),
            uuid::Uuid::new_v4().simple()
        ));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path).expect("temp dir should be created");
        path
    }

    #[test]
    fn test_controller_persistent_identity_and_alias() -> Result<(), FfiAirShipError> {
        let storage_dir = unique_test_dir("identity");
        let downloads_dir = storage_dir.join("Received");
        let controller = AirShipCoreController::new(
            storage_dir.to_string_lossy().to_string(),
            downloads_dir.to_string_lossy().to_string(),
            "My Device".to_string(),
        )?;
        let initial_id = controller.get_local_user_name_id()?;
        assert!(initial_id.starts_with("USER_"));
        assert_eq!(controller.get_local_fingerprint()?.len(), 64);
        assert_eq!(controller.get_local_display_alias()?, "My Device");
        assert_eq!(controller.get_local_avatar_emoji()?, "😊");
        assert_eq!(controller.get_local_device_name()?, "");

        let with_device_name =
            controller.update_local_device_name("  Felix's iPhone  ".to_string())?;
        assert_eq!(with_device_name.device_name, "Felix's iPhone");
        assert_eq!(controller.get_local_device_name()?, "Felix's iPhone");

        let renamed = controller.update_local_alias("Updated Mac".to_string())?;
        assert_eq!(renamed.display_alias, "Updated Mac");
        assert_eq!(renamed.avatar_emoji, "😊");
        assert_eq!(renamed.device_name, "Felix's iPhone");
        assert_eq!(renamed.user_name_id, initial_id);

        let with_emoji = controller.update_local_avatar_emoji("🚀".to_string())?;
        assert_eq!(with_emoji.avatar_emoji, "🚀");
        assert_eq!(with_emoji.display_alias, "Updated Mac");
        assert_eq!(with_emoji.device_name, "Felix's iPhone");

        let reloaded = AirShipCoreController::new(
            storage_dir.to_string_lossy().to_string(),
            downloads_dir.to_string_lossy().to_string(),
            "Ignored Default".to_string(),
        )?;
        assert_eq!(reloaded.get_local_user_name_id()?, initial_id);
        assert_eq!(reloaded.get_local_display_alias()?, "Updated Mac");
        assert_eq!(reloaded.get_local_avatar_emoji()?, "🚀");
        assert_eq!(reloaded.get_local_device_name()?, "Felix's iPhone");

        let reset = reloaded.reset_local_identity("Fallback".to_string())?;
        assert_ne!(reset.user_name_id, initial_id);
        assert_eq!(reset.display_alias, "Updated Mac");
        assert_eq!(reset.avatar_emoji, "😊");
        assert_eq!(reset.device_name, "Felix's iPhone");

        let _ = std::fs::remove_dir_all(&storage_dir);
        Ok(())
    }

    #[test]
    fn test_controller_peer_persistence_and_trust_evaluation() -> Result<(), FfiAirShipError> {
        let storage_dir = unique_test_dir("peers");
        let downloads_dir = storage_dir.join("Received");
        let controller = AirShipCoreController::new(
            storage_dir.to_string_lossy().to_string(),
            downloads_dir.to_string_lossy().to_string(),
            "Host".to_string(),
        )?;
        let test_fingerprint = "1".repeat(64);
        controller.add_peer(
            "USER_REMOTE".to_string(),
            "Remote User".to_string(),
            test_fingerprint.clone(),
            false,
            "🦊".to_string(),
            "Remote iPhone".to_string(),
        )?;
        let listed = controller.list_all_peers()?;
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].avatar_emoji, "🦊");
        assert_eq!(listed[0].device_name, "Remote iPhone");

        assert_eq!(
            controller.evaluate_sender_trust(
                "USER_REMOTE".to_string(),
                test_fingerprint.clone(),
                true
            )?,
            FfiTransferDecision::RequireManualApproval { status_code: 202 }
        );

        controller.set_peer_trust_status("USER_REMOTE".to_string(), true)?;
        assert_eq!(
            controller.evaluate_sender_trust(
                "USER_REMOTE".to_string(),
                test_fingerprint.clone(),
                false
            )?,
            FfiTransferDecision::RequireManualApproval { status_code: 202 }
        );
        assert_eq!(
            controller.evaluate_sender_trust(
                "USER_REMOTE".to_string(),
                test_fingerprint.clone(),
                true
            )?,
            FfiTransferDecision::AutoDownloadDirectly { status_code: 200 }
        );
        assert_eq!(
            controller.evaluate_sender_trust("USER_REMOTE".to_string(), "2".repeat(64), true)?,
            FfiTransferDecision::RequireManualApproval { status_code: 202 }
        );

        assert!(controller.remove_peer("USER_REMOTE".to_string())?);
        assert_eq!(controller.list_all_peers()?.len(), 0);
        let _ = std::fs::remove_dir_all(&storage_dir);
        Ok(())
    }

    #[test]
    fn test_controller_end_to_end_loopback_transfer() -> Result<(), FfiAirShipError> {
        let sender_storage = unique_test_dir("sender");
        let receiver_storage = unique_test_dir("receiver");
        let receiver_downloads = receiver_storage.join("Received");
        let payload_file = sender_storage.join("hello.txt");
        std::fs::write(&payload_file, b"AirShip file bytes").expect("write test file");

        let sender = AirShipCoreController::new(
            sender_storage.to_string_lossy().to_string(),
            sender_storage
                .join("Received")
                .to_string_lossy()
                .to_string(),
            "Sender Device".to_string(),
        )?;
        let receiver = AirShipCoreController::new(
            receiver_storage.to_string_lossy().to_string(),
            receiver_downloads.to_string_lossy().to_string(),
            "Receiver Device".to_string(),
        )?;

        let (event_tx, event_rx) = mpsc::channel();
        let port = receiver.start_listening(
            "127.0.0.1".to_string(),
            0,
            Box::new(TestIncomingEventCallback { event_tx }),
        )?;
        assert!(receiver.is_listening());
        assert_eq!(receiver.bound_listening_port()?, Some(port));

        let sender_phases = Arc::new(Mutex::new(Vec::new()));
        let sender_phases_clone = Arc::clone(&sender_phases);
        let sender_clone = Arc::clone(&sender);
        let file_path_str = payload_file.to_string_lossy().to_string();
        let send_handle = thread::spawn(move || {
            sender_clone.send_package(
                "127.0.0.1".to_string(),
                port,
                vec![
                    FfiOutgoingTransferItem {
                        id: "item_1".to_string(),
                        name: "hello.txt".to_string(),
                        byte_size: 18,
                        mime_type: "text/plain".to_string(),
                        is_text_snippet: false,
                        payload_source: FfiOutgoingPayloadSource::FilePath {
                            path: file_path_str,
                        },
                    },
                    FfiOutgoingTransferItem {
                        id: "item_2".to_string(),
                        name: "snippet.txt".to_string(),
                        byte_size: 9,
                        mime_type: "text/plain".to_string(),
                        is_text_snippet: true,
                        payload_source: FfiOutgoingPayloadSource::TextContent {
                            text: "Hi there!".to_string(),
                        },
                    },
                ],
                Box::new(TestProgressCallback {
                    phases: sender_phases_clone,
                }),
            )
        });

        let offer = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(FfiIncomingPackageEvent::OfferReceived { offer }) => offer,
            other => panic!("Expected OfferReceived, got {other:?}"),
        };
        assert_eq!(offer.sender_alias, "Sender Device");
        assert_eq!(offer.items.len(), 2);

        let receiver_phases = Arc::new(Mutex::new(Vec::new()));
        let downloaded = receiver.download_incoming_items(
            offer.package_id,
            vec!["item_1".to_string(), "item_2".to_string()],
            Box::new(TestProgressCallback {
                phases: receiver_phases,
            }),
        )?;
        assert_eq!(downloaded.len(), 2);
        assert_eq!(downloaded[1].text_content.as_deref(), Some("Hi there!"));
        let saved_path = downloaded[0]
            .saved_file_path
            .as_ref()
            .expect("file path expected");
        assert_eq!(
            std::fs::read(saved_path).expect("read saved file"),
            b"AirShip file bytes"
        );

        let send_result = send_handle.join().expect("sender thread should join");
        assert_eq!(send_result, Ok(()));
        assert!(
            sender_phases
                .lock()
                .expect("lock")
                .contains(&FfiTransferProgressPhase::Completed)
        );

        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&sender_storage);
        let _ = std::fs::remove_dir_all(&receiver_storage);
        Ok(())
    }

    struct TestFfiByteStream {
        bytes: Vec<u8>,
        offset: Mutex<usize>,
    }

    impl FfiPayloadByteStream for TestFfiByteStream {
        fn read_chunk(&self, max_bytes: u64) -> Result<Vec<u8>, FfiAirShipError> {
            let mut offset = self.offset.lock().expect("offset lock");
            if *offset >= self.bytes.len() {
                return Ok(Vec::new());
            }
            let chunk_len = max_bytes.min((self.bytes.len() - *offset) as u64) as usize;
            let end = *offset + chunk_len;
            let slice = self.bytes[*offset..end].to_vec();
            *offset = end;
            Ok(slice)
        }
    }

    struct TestFfiByteStreamProvider {
        payload: Vec<u8>,
    }

    impl FfiPayloadByteStreamProvider for TestFfiByteStreamProvider {
        fn open_stream(&self) -> Result<Arc<dyn FfiPayloadByteStream>, FfiAirShipError> {
            Ok(Arc::new(TestFfiByteStream {
                bytes: self.payload.clone(),
                offset: Mutex::new(0),
            }))
        }
    }

    #[test]
    fn test_controller_stream_provider_and_raw_bytes_transfer() -> Result<(), FfiAirShipError> {
        let sender_storage = unique_test_dir("ffi_stream_sender");
        let receiver_storage = unique_test_dir("ffi_stream_receiver");
        let receiver_downloads = receiver_storage.join("Received");

        let sender = AirShipCoreController::new(
            sender_storage.to_string_lossy().to_string(),
            sender_storage
                .join("Received")
                .to_string_lossy()
                .to_string(),
            "Android Sender".to_string(),
        )?;
        let receiver = AirShipCoreController::new(
            receiver_storage.to_string_lossy().to_string(),
            receiver_downloads.to_string_lossy().to_string(),
            "Android Receiver".to_string(),
        )?;
        assert!(!receiver.is_authenticated_session());
        receiver.set_authenticated_session(true);
        assert!(receiver.is_authenticated_session());

        let (event_tx, event_rx) = mpsc::channel();
        let port = receiver.start_listening(
            "127.0.0.1".to_string(),
            0,
            Box::new(TestIncomingEventCallback { event_tx }),
        )?;

        let raw_bytes = b"inline-raw-bytes".to_vec();
        let stream_bytes = vec![0x7Au8; 131_072];
        let provider = Arc::new(TestFfiByteStreamProvider {
            payload: stream_bytes.clone(),
        });

        let sender_clone = Arc::clone(&sender);
        let raw_clone = raw_bytes.clone();
        let send_handle = thread::spawn(move || {
            sender_clone.send_package(
                "127.0.0.1".to_string(),
                port,
                vec![
                    FfiOutgoingTransferItem {
                        id: "raw_1".to_string(),
                        name: "raw.bin".to_string(),
                        byte_size: raw_clone.len() as u64,
                        mime_type: "application/octet-stream".to_string(),
                        is_text_snippet: false,
                        payload_source: FfiOutgoingPayloadSource::RawBytes { bytes: raw_clone },
                    },
                    FfiOutgoingTransferItem {
                        id: "stream_1".to_string(),
                        name: "streamed.bin".to_string(),
                        byte_size: stream_bytes.len() as u64,
                        mime_type: "application/octet-stream".to_string(),
                        is_text_snippet: false,
                        payload_source: FfiOutgoingPayloadSource::StreamProvider { provider },
                    },
                ],
                Box::new(TestProgressCallback {
                    phases: Arc::new(Mutex::new(Vec::new())),
                }),
            )
        });

        let offer = match event_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(FfiIncomingPackageEvent::OfferReceived { offer }) => offer,
            other => panic!("Expected OfferReceived, got {other:?}"),
        };
        let downloaded = receiver.download_incoming_items(
            offer.package_id,
            vec!["raw_1".to_string(), "stream_1".to_string()],
            Box::new(TestProgressCallback {
                phases: Arc::new(Mutex::new(Vec::new())),
            }),
        )?;
        assert_eq!(downloaded.len(), 2);
        let raw_path = downloaded[0].saved_file_path.as_ref().expect("raw path");
        let stream_path = downloaded[1].saved_file_path.as_ref().expect("stream path");
        assert_eq!(std::fs::read(raw_path).expect("read raw"), raw_bytes);
        assert_eq!(
            std::fs::read(stream_path).expect("read stream"),
            vec![0x7Au8; 131_072]
        );

        let send_result = send_handle.join().expect("sender thread should join");
        assert_eq!(send_result, Ok(()));

        receiver.stop_listening()?;
        let _ = std::fs::remove_dir_all(&sender_storage);
        let _ = std::fs::remove_dir_all(&receiver_storage);
        Ok(())
    }
}
