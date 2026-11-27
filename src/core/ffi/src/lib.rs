//! Thin UniFFI boundary exposing thread-safe controllers and callbacks to Swift and Kotlin.

uniffi::setup_scaffolding!();

pub mod controller;
pub mod data_models;

// -----------------------------------------------------------------------------
// 3. Unit Tests
// -----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use airship_primitives::errors::AirShipError;

    use crate::{controller::AirShipCoreController, data_models::FfiOutgoingItem};

    #[test]
    fn test_controller_initialization_and_identity() -> Result<(), AirShipError> {
        let controller = AirShipCoreController::new("DEV_USER")?;
        assert_eq!(controller.get_local_user_name_id(), "USER_DEV_USER");
        assert_eq!(controller.get_local_fingerprint().len(), 64);
        assert!(!controller.is_broadcasting());

        controller.start_broadcasting_presence()?;
        assert!(controller.is_broadcasting());

        controller.stop_broadcasting_presence()?;
        assert!(!controller.is_broadcasting());
        Ok(())
    }

    #[test]
    fn test_controller_peer_management() -> Result<(), AirShipError> {
        let controller = AirShipCoreController::new("DEV_USER")?;
        let test_fingerprint = "1".repeat(64);
        controller.add_peer("USER_REMOTE", "Remote User", &test_fingerprint, false)?;

        let peers = controller.list_all_peers()?;
        assert_eq!(peers.len(), 1);
        assert!(!peers[0].is_trusted);

        controller.set_peer_trust_status("USER_REMOTE", true)?;
        let updated_peers = controller.list_all_peers()?;
        assert!(updated_peers[0].is_trusted);

        let removed = controller.remove_peer("USER_REMOTE")?;
        assert!(removed);
        assert_eq!(controller.list_all_peers()?.len(), 0);
        Ok(())
    }

    #[test]
    fn test_controller_tcp_listener_and_transfer() -> Result<(), AirShipError> {
        let receiver = AirShipCoreController::new("RECEIVER")?;
        let sender = AirShipCoreController::new("SENDER")?;

        let assigned_port = receiver.start_tcp_listener("127.0.0.1", 0)?;
        assert_eq!(receiver.bound_tcp_port()?, Some(assigned_port));

        let outgoing_item = FfiOutgoingItem {
            item_name: "hello.txt".to_string(),
            mime_type: "text/plain".to_string(),
            payload_bytes: b"AirShip TCP payload via FFI controller".to_vec(),
        };

        let status_code = sender.send_tcp_payload("127.0.0.1", assigned_port, &outgoing_item)?;
        assert_eq!(status_code, 202);

        let received = receiver.drain_received_tcp_packages()?;
        assert_eq!(received.len(), 1);
        assert_eq!(received[0].item_payloads.len(), 1);
        assert_eq!(received[0].item_payloads[0], outgoing_item.payload_bytes);
        assert!(receiver.drain_received_tcp_packages()?.is_empty());

        receiver.stop_tcp_listener()?;
        assert_eq!(receiver.bound_tcp_port()?, None);
        Ok(())
    }
}
