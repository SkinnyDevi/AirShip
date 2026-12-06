use airship_domain::peer_entity::PeerEntity;
use airship_primitives::bytebuffer::ByteBuffer;
use airship_primitives::constants::ED25519_PUBLIC_KEY_LENGTH;
use airship_primitives::cryptohash::{CryptoHash, compute_bytes_sha256_hex};
use airship_primitives::errors::AirShipError;
use airship_primitives::peer::PeerId;

use ed25519_dalek::SigningKey;
use rand::rngs::OsRng;

use crate::constants::ED25519_SECRET_KEY_LENGTH;
use crate::identity::{IdentityKeypair, TlsCertificatePin};

fn derive_peer_id_from_fingerprint(fingerprint_hex: &str) -> Result<PeerId, AirShipError> {
    let prefix = fingerprint_hex
        .get(..8)
        .ok_or(AirShipError::InvalidFingerprintLength {
            actual_length: fingerprint_hex.len(),
        })?;

    let derived_id = format!("USER_{}", prefix.to_ascii_uppercase());
    PeerId::new(derived_id)
}

pub fn identity_keypair_from_secret_bytes(
    secret_bytes: [u8; ED25519_SECRET_KEY_LENGTH],
) -> Result<IdentityKeypair, AirShipError> {
    let signing_key = SigningKey::from_bytes(&secret_bytes);
    let public_bytes = signing_key.verifying_key().to_bytes().to_vec();
    let fingerprint_hex = compute_bytes_sha256_hex(&public_bytes);
    let peer_id = derive_peer_id_from_fingerprint(&fingerprint_hex)?;
    let fingerprint = CryptoHash::from_hex(fingerprint_hex)?;

    IdentityKeypair::new(public_bytes, secret_bytes.to_vec(), peer_id, fingerprint)
}

fn format_simulated_fingerprint(public_key_slice: &[u8]) -> String {
    let mut hex_string = String::with_capacity(64);
    for byte_value in public_key_slice.iter().take(32) {
        let high_nibble = char::from_digit((byte_value >> 4) as u32, 16);
        let low_nibble = char::from_digit((byte_value & 0x0f) as u32, 16);

        if let Some(character) = high_nibble {
            hex_string.push(character);
        }

        if let Some(character) = low_nibble {
            hex_string.push(character);
        }
    }

    while hex_string.len() < 64 {
        hex_string.push('0');
    }

    hex_string
}

pub trait IdentityKeyGenerator: Send + Sync {
    fn generate_persistent_identity(
        &self,
        user_name_alias: &str,
    ) -> Result<IdentityKeypair, AirShipError>;
}

pub trait CertificateValidator: Send + Sync {
    fn validate_peer_certificate(
        &self,
        peer: &PeerEntity,
        presented_certificate_bytes: &ByteBuffer,
    ) -> Result<bool, AirShipError>;
}

#[derive(Debug, Default)]
pub struct Ed25519IdentityGenerator;

impl Ed25519IdentityGenerator {
    pub fn new() -> Self {
        Self
    }
}

impl IdentityKeyGenerator for Ed25519IdentityGenerator {
    fn generate_persistent_identity(
        &self,
        _user_name_alias: &str,
    ) -> Result<IdentityKeypair, AirShipError> {
        let signing_key = SigningKey::generate(&mut OsRng);
        let secret_bytes = signing_key.to_bytes();
        identity_keypair_from_secret_bytes(secret_bytes)
    }
}

#[derive(Debug, Default)]
pub struct MockIdentityKeyGenerator;
impl MockIdentityKeyGenerator {
    pub fn new() -> Self {
        Self
    }
}

impl IdentityKeyGenerator for MockIdentityKeyGenerator {
    fn generate_persistent_identity(
        &self,
        user_name_alias: &str,
    ) -> Result<IdentityKeypair, AirShipError> {
        let public_bytes = vec![0x42u8; ED25519_PUBLIC_KEY_LENGTH];
        let secret_bytes = vec![0x24u8; ED25519_SECRET_KEY_LENGTH];
        let peer_id_string = format!("USER_{user_name_alias}");
        let peer_id = PeerId::new(peer_id_string)?;
        let hex_string = format_simulated_fingerprint(&public_bytes);
        let fingerprint = CryptoHash::from_hex(hex_string)?;

        IdentityKeypair::new(public_bytes, secret_bytes, peer_id, fingerprint)
    }
}

#[derive(Debug, Default)]
pub struct MockCertificateValidator;
impl MockCertificateValidator {
    pub fn new() -> Self {
        Self
    }
}

impl CertificateValidator for MockCertificateValidator {
    fn validate_peer_certificate(
        &self,
        peer: &PeerEntity,
        presented_certificate_bytes: &ByteBuffer,
    ) -> Result<bool, AirShipError> {
        if presented_certificate_bytes.is_empty() {
            return Err(AirShipError::EmptyPayload);
        }

        let pin = TlsCertificatePin::new(peer.fingerprint().clone());
        Ok(pin.verify_fingerprint(peer.fingerprint()))
    }
}
