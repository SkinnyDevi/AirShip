use std::{
    net::{IpAddr, SocketAddr},
    sync::Arc,
};

use airship_crypto::{
    generator::{IdentityKeyGenerator, MockIdentityKeyGenerator},
    identity::IdentityKeypair,
};
use airship_domain::{
    constants::{PayloadKind, TrustLevel},
    manifest::{PackageManifest, PackageManifestItem},
    peer_entity::PeerEntity,
    trust_evaluator::{DefaultTrustEvaluator, TransferDecision, TrustEvaluator},
};
use airship_network::{
    constants::DEFAULT_STREAM_PORT,
    discover_service_info::DiscoveredServiceInfo,
    mock::{MockMdnsAdvertiser, MockPackageSender},
    network_interfaces::{MdnsAdvertiser, PackageReceiver, PackageSender},
    tcp_receiver::TcpPackageReceiver,
    tcp_transfer::TcpPackageSender,
};
use airship_primitives::{
    bytebuffer::ByteBuffer, cryptohash::CryptoHash, errors::AirShipError, peer::PeerId,
};
use airship_storage::{
    storage_engine::InMemoryStorageEngine,
    store::{TrustReadStore, TrustWriteStore},
};

use crate::data_models::{FfiError, FfiOutgoingItem, FfiPeerInfo, FfiReceivedPackage};

fn parse_socket_address(host: &str, port: u16) -> Result<SocketAddr, AirShipError> {
    let ip_address = host
        .parse::<IpAddr>()
        .map_err(|error| AirShipError::NetworkFailure {
            message: format!("Invalid IP address '{host}': {error}"),
        })?;
    Ok(SocketAddr::new(ip_address, port))
}

fn build_single_item_manifest(
    sender_identifier: PeerId,
    outgoing_item: &FfiOutgoingItem,
) -> Result<PackageManifest, AirShipError> {
    let placeholder_checksum = CryptoHash::from_hex("a".repeat(64))?;
    let manifest_item = PackageManifestItem::new(
        "item-1".to_string(),
        outgoing_item.item_name.clone(),
        outgoing_item.payload_bytes.len() as u64,
        outgoing_item.mime_type.clone(),
        PayloadKind::Files,
        placeholder_checksum,
    );
    PackageManifest::new(
        "pkg-tcp-1".to_string(),
        sender_identifier,
        vec![manifest_item],
    )
}

#[derive(uniffi::Object)]
pub struct AirShipCoreController {
    local_identity: IdentityKeypair,
    storage_engine: Arc<InMemoryStorageEngine>,
    trust_evaluator: Arc<dyn TrustEvaluator>,
    advertiser: Arc<dyn MdnsAdvertiser>,
    package_sender: Arc<dyn PackageSender>,
    tcp_receiver: Arc<TcpPackageReceiver>,
}

impl AirShipCoreController {
    pub fn new(local_alias: &str) -> Result<Self, AirShipError> {
        let key_generator = MockIdentityKeyGenerator::new();
        let local_identity = key_generator.generate_persistent_identity(local_alias)?;
        let storage_engine = Arc::new(InMemoryStorageEngine::new());
        let trust_evaluator = Arc::new(DefaultTrustEvaluator::new());
        let advertiser = Arc::new(MockMdnsAdvertiser::new());
        let package_sender = Arc::new(MockPackageSender::new());
        let tcp_receiver = Arc::new(TcpPackageReceiver::new(true));

        Ok(Self {
            local_identity,
            storage_engine,
            trust_evaluator,
            advertiser,
            package_sender,
            tcp_receiver,
        })
    }

    pub fn get_local_user_name_id(&self) -> String {
        self.local_identity.derived_peer_id().as_str().to_string()
    }

    pub fn get_local_fingerprint(&self) -> String {
        self.local_identity
            .public_fingerprint()
            .as_str()
            .to_string()
    }

    pub fn start_broadcasting_presence(&self) -> Result<(), AirShipError> {
        let service_info = DiscoveredServiceInfo::new(
            self.local_identity.derived_peer_id().clone(),
            self.get_local_user_name_id(),
            DEFAULT_STREAM_PORT,
            self.local_identity.public_fingerprint().clone(),
            "1.0".to_string(),
        );

        self.advertiser.start_advertising(&service_info)
    }

    pub fn stop_broadcasting_presence(&self) -> Result<(), AirShipError> {
        self.advertiser.stop_advertising()
    }

    pub fn is_broadcasting(&self) -> bool {
        self.advertiser.is_advertising()
    }

    pub fn list_all_peers(&self) -> Result<Vec<FfiPeerInfo>, AirShipError> {
        let peer_entities = self.storage_engine.list_all_peers()?;
        let mapped_infos = peer_entities
            .into_iter()
            .map(|entity| FfiPeerInfo {
                peer_identifier: entity.peer_identifier().as_str().to_string(),
                display_alias: entity.display_alias().to_string(),
                fingerprint_hex: entity.fingerprint().as_str().to_string(),
                is_trusted: entity.is_trusted(),
            })
            .collect();

        Ok(mapped_infos)
    }

    pub fn set_peer_trust_status(
        &self,
        peer_identifier: &str,
        is_trusted: bool,
    ) -> Result<(), AirShipError> {
        let peer_id = PeerId::new(peer_identifier.to_string())?;
        let trust_level = if is_trusted {
            TrustLevel::TrustedAutoDownload
        } else {
            TrustLevel::UntrustedPrompt
        };
        self.storage_engine
            .update_trust_level(&peer_id, trust_level)
    }

    pub fn add_peer(
        &self,
        peer_identifier: &str,
        display_alias: &str,
        fingerprint_hex: &str,
        is_trusted: bool,
    ) -> Result<(), AirShipError> {
        let peer_id = PeerId::new(peer_identifier.to_string())?;
        let fingerprint = CryptoHash::from_hex(fingerprint_hex.to_string())?;
        let trust_level = if is_trusted {
            TrustLevel::TrustedAutoDownload
        } else {
            TrustLevel::UntrustedPrompt
        };
        let entity = PeerEntity::new(peer_id, display_alias.to_string(), fingerprint, trust_level);
        self.storage_engine.save_peer(entity)
    }

    pub fn remove_peer(&self, peer_identifier: &str) -> Result<bool, AirShipError> {
        let peer_id = PeerId::new(peer_identifier.to_string())?;
        self.storage_engine.delete_peer(&peer_id)
    }

    pub fn evaluate_incoming_package(
        &self,
        sender_identifier: &str,
        manifest: &PackageManifest,
    ) -> Result<TransferDecision, AirShipError> {
        let peer_id = PeerId::new(sender_identifier.to_string())?;
        let stored_peer = self.storage_engine.find_peer_by_identifier(&peer_id)?;

        if let Some(peer_entity) = stored_peer {
            self.trust_evaluator
                .evaluate_incoming_package(&peer_entity, manifest)
        } else {
            let unknown_peer = PeerEntity::new(
                peer_id,
                "Unknown Peer".to_string(),
                CryptoHash::from_hex("0".repeat(64))?,
                TrustLevel::UntrustedPrompt,
            );
            self.trust_evaluator
                .evaluate_incoming_package(&unknown_peer, manifest)
        }
    }

    pub fn send_package_to_peer(
        &self,
        peer_identifier: &str,
        manifest: &PackageManifest,
        payload_data: &ByteBuffer,
    ) -> Result<u16, AirShipError> {
        let peer_id = PeerId::new(peer_identifier.to_string())?;
        let stored_peer = self.storage_engine.find_peer_by_identifier(&peer_id)?;
        let target_peer = stored_peer.ok_or_else(|| AirShipError::PeerNotFound {
            peer_identifier: peer_identifier.to_string(),
        })?;

        self.package_sender
            .send_package(&target_peer, manifest, payload_data)
    }

    pub fn start_tcp_listener(&self, bind_host: &str, port: u16) -> Result<u16, AirShipError> {
        let socket_address = parse_socket_address(bind_host, port)?;
        self.tcp_receiver.bind_socket_address(socket_address)
    }

    pub fn stop_tcp_listener(&self) -> Result<(), AirShipError> {
        self.tcp_receiver.stop_listening()
    }

    pub fn bound_tcp_port(&self) -> Result<Option<u16>, AirShipError> {
        self.tcp_receiver.bound_port()
    }

    pub fn drain_received_tcp_packages(&self) -> Result<Vec<FfiReceivedPackage>, AirShipError> {
        let received = self.tcp_receiver.drain_received_packages()?;
        let mapped = received
            .into_iter()
            .map(|package| FfiReceivedPackage {
                item_payloads: package.item_payloads,
            })
            .collect();
        Ok(mapped)
    }

    pub fn send_tcp_payload(
        &self,
        target_host: &str,
        target_port: u16,
        outgoing_item: &FfiOutgoingItem,
    ) -> Result<u16, AirShipError> {
        let socket_address = parse_socket_address(target_host, target_port)?;
        let payload_buffer = ByteBuffer::new(outgoing_item.payload_bytes.clone());
        let manifest =
            build_single_item_manifest(self.local_identity.derived_peer_id().clone(), outgoing_item)?;
        let tcp_sender = TcpPackageSender::new(socket_address);
        tcp_sender.send_package_to_address(socket_address, &manifest, &payload_buffer)
    }
}

#[uniffi::export]
impl AirShipCoreController {
    #[uniffi::constructor]
    pub fn create(local_alias: String) -> Result<Self, FfiError> {
        Self::new(&local_alias).map_err(FfiError::from)
    }

    pub fn local_user_name_id(&self) -> String {
        self.get_local_user_name_id()
    }

    pub fn local_fingerprint(&self) -> String {
        self.get_local_fingerprint()
    }

    pub fn start_broadcasting(&self) -> Result<(), FfiError> {
        self.start_broadcasting_presence().map_err(FfiError::from)
    }

    pub fn stop_broadcasting(&self) -> Result<(), FfiError> {
        self.stop_broadcasting_presence().map_err(FfiError::from)
    }

    pub fn is_broadcasting_active(&self) -> bool {
        self.is_broadcasting()
    }

    pub fn peers_snapshot(&self) -> Result<Vec<FfiPeerInfo>, FfiError> {
        self.list_all_peers().map_err(FfiError::from)
    }

    pub fn update_peer_trust(&self, peer_identifier: String, is_trusted: bool) -> Result<(), FfiError> {
        self.set_peer_trust_status(&peer_identifier, is_trusted)
            .map_err(FfiError::from)
    }

    pub fn register_peer(
        &self,
        peer_identifier: String,
        display_alias: String,
        fingerprint_hex: String,
        is_trusted: bool,
    ) -> Result<(), FfiError> {
        self.add_peer(&peer_identifier, &display_alias, &fingerprint_hex, is_trusted)
            .map_err(FfiError::from)
    }

    pub fn delete_peer(&self, peer_identifier: String) -> Result<bool, FfiError> {
        self.remove_peer(&peer_identifier).map_err(FfiError::from)
    }

    pub fn start_tcp_server(&self, bind_host: String, port: u16) -> Result<u16, FfiError> {
        self.start_tcp_listener(&bind_host, port)
            .map_err(FfiError::from)
    }

    pub fn stop_tcp_server(&self) -> Result<(), FfiError> {
        self.stop_tcp_listener().map_err(FfiError::from)
    }

    pub fn active_tcp_port(&self) -> Result<Option<u16>, FfiError> {
        self.bound_tcp_port().map_err(FfiError::from)
    }

    pub fn poll_received_tcp_packages(&self) -> Result<Vec<FfiReceivedPackage>, FfiError> {
        self.drain_received_tcp_packages().map_err(FfiError::from)
    }

    pub fn send_tcp_item(
        &self,
        target_host: String,
        target_port: u16,
        outgoing_item: FfiOutgoingItem,
    ) -> Result<u16, FfiError> {
        self.send_tcp_payload(&target_host, target_port, &outgoing_item)
            .map_err(FfiError::from)
    }
}
