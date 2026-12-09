use airship_domain::constants::DEFAULT_AVATAR_EMOJI;
use airship_primitives::constants::ED25519_PUBLIC_KEY_LENGTH;
use airship_primitives::cryptohash::CryptoHash;
use airship_primitives::errors::AirShipError;
use airship_primitives::peer::PeerId;

use crate::constants::TLS_PROTOCOL_VERSION_1_3;

fn normalize_avatar_emoji(raw_emoji: impl Into<String>) -> String {
    let raw = raw_emoji.into();
    let trimmed = raw.trim();

    if trimmed.is_empty() {
        DEFAULT_AVATAR_EMOJI.to_string()
    } else {
        trimmed.to_string()
    }
}

fn normalize_device_name(raw_name: impl Into<String>) -> String {
    raw_name.into().trim().to_string()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IdentityKeypair {
    public_key_bytes: Vec<u8>,
    secret_key_bytes: Vec<u8>,
    derived_peer_id: PeerId,
    public_fingerprint: CryptoHash,
}

impl IdentityKeypair {
    pub fn new(
        public_key_bytes: Vec<u8>,
        secret_key_bytes: Vec<u8>,
        derived_peer_id: PeerId,
        public_fingerprint: CryptoHash,
    ) -> Result<Self, AirShipError> {
        if public_key_bytes.len() != ED25519_PUBLIC_KEY_LENGTH {
            return Err(AirShipError::InvalidPublicKeyLength {
                actual_length: public_key_bytes.len(),
            });
        }

        Ok(Self {
            public_key_bytes,
            secret_key_bytes,
            derived_peer_id,
            public_fingerprint,
        })
    }

    pub fn public_key_bytes(&self) -> &[u8] {
        &self.public_key_bytes
    }

    pub fn secret_key_bytes(&self) -> &[u8] {
        &self.secret_key_bytes
    }

    pub fn derived_peer_id(&self) -> &PeerId {
        &self.derived_peer_id
    }

    pub fn public_fingerprint(&self) -> &CryptoHash {
        &self.public_fingerprint
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PersistentDeviceIdentity {
    keypair: IdentityKeypair,
    display_alias: String,
    avatar_emoji: String,
    device_name: String,
}

impl PersistentDeviceIdentity {
    pub fn new(keypair: IdentityKeypair, display_alias: String) -> Self {
        Self {
            keypair,
            display_alias,
            avatar_emoji: DEFAULT_AVATAR_EMOJI.to_string(),
            device_name: String::new(),
        }
    }

    pub fn with_avatar_emoji(mut self, avatar_emoji: impl Into<String>) -> Self {
        self.avatar_emoji = normalize_avatar_emoji(avatar_emoji);
        self
    }

    pub fn with_device_name(mut self, device_name: impl Into<String>) -> Self {
        self.device_name = normalize_device_name(device_name);
        self
    }

    pub fn keypair(&self) -> &IdentityKeypair {
        &self.keypair
    }

    pub fn user_name_id(&self) -> &str {
        self.keypair.derived_peer_id().as_str()
    }

    pub fn display_alias(&self) -> &str {
        &self.display_alias
    }

    pub fn avatar_emoji(&self) -> &str {
        &self.avatar_emoji
    }

    pub fn device_name(&self) -> &str {
        &self.device_name
    }

    pub fn fingerprint_hex(&self) -> &str {
        self.keypair.public_fingerprint().as_str()
    }

    pub fn public_key_bytes(&self) -> &[u8] {
        self.keypair.public_key_bytes()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TlsCertificatePin {
    pinned_fingerprint: CryptoHash,
}

impl TlsCertificatePin {
    pub fn new(pinned_fingerprint: CryptoHash) -> Self {
        Self { pinned_fingerprint }
    }

    pub fn verify_fingerprint(&self, candidate_fingerprint: &CryptoHash) -> bool {
        &self.pinned_fingerprint == candidate_fingerprint
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TlsConfiguration {
    protocol_version: &'static str,
    identity_keypair: IdentityKeypair,
}

impl TlsConfiguration {
    pub fn new(identity_keypair: IdentityKeypair) -> Self {
        Self {
            protocol_version: TLS_PROTOCOL_VERSION_1_3,
            identity_keypair,
        }
    }

    pub fn protocol_version(&self) -> &'static str {
        self.protocol_version
    }

    pub fn identity_keypair(&self) -> &IdentityKeypair {
        &self.identity_keypair
    }
}
