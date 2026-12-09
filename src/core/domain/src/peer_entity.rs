use airship_primitives::cryptohash::CryptoHash;
use airship_primitives::peer::PeerId;

use crate::constants::{DEFAULT_AVATAR_EMOJI, TrustLevel};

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
pub struct PeerEntity {
    peer_identifier: PeerId,
    display_alias: String,
    fingerprint: CryptoHash,
    trust_level: TrustLevel,
    avatar_emoji: String,
    device_name: String,
}

impl PeerEntity {
    pub fn new(
        peer_identifier: PeerId,
        display_alias: String,
        fingerprint: CryptoHash,
        trust_level: TrustLevel,
    ) -> Self {
        Self {
            peer_identifier,
            display_alias,
            fingerprint,
            trust_level,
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

    pub fn peer_identifier(&self) -> &PeerId {
        &self.peer_identifier
    }

    pub fn display_alias(&self) -> &str {
        &self.display_alias
    }

    pub fn fingerprint(&self) -> &CryptoHash {
        &self.fingerprint
    }

    pub fn trust_level(&self) -> TrustLevel {
        self.trust_level
    }

    pub fn avatar_emoji(&self) -> &str {
        &self.avatar_emoji
    }

    pub fn device_name(&self) -> &str {
        &self.device_name
    }

    pub fn is_trusted(&self) -> bool {
        self.trust_level == TrustLevel::TrustedAutoDownload
    }
}
