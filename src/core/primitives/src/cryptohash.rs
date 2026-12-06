use std::fs::File;
use std::io::Read;
use std::path::Path;

use sha2::{Digest, Sha256};

use crate::constants::{DEFAULT_CHUNK_SIZE_BYTES, FINGERPRINT_HEX_LENGTH};
use crate::errors::AirShipError;
use crate::hex::validate_hex_character;

pub fn encode_lowercase_hex(raw_bytes: &[u8]) -> String {
    let mut hex_output = String::with_capacity(raw_bytes.len() * 2);
    for byte_value in raw_bytes {
        let high = char::from_digit((byte_value >> 4) as u32, 16).unwrap_or('0');
        let low = char::from_digit((byte_value & 0x0f) as u32, 16).unwrap_or('0');
        hex_output.push(high);
        hex_output.push(low);
    }

    hex_output
}

pub fn compute_bytes_sha256_hex(raw_bytes: &[u8]) -> String {
    let digest = Sha256::digest(raw_bytes);
    encode_lowercase_hex(&digest)
}

pub fn compute_file_sha256_hex(file_path: &Path) -> Result<String, AirShipError> {
    let mut file = File::open(file_path).map_err(|error| AirShipError::StorageFailure {
        message: format!("Failed opening file for hashing: {error}"),
    })?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; DEFAULT_CHUNK_SIZE_BYTES];

    loop {
        let bytes_read = file
            .read(&mut buffer)
            .map_err(|error| AirShipError::StorageFailure {
                message: format!("Failed reading file for hashing: {error}"),
            })?;

        if bytes_read == 0 {
            break;
        }

        hasher.update(&buffer[..bytes_read]);
    }

    Ok(encode_lowercase_hex(&hasher.finalize()))
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct CryptoHash {
    hex_digest: String,
}

impl CryptoHash {
    pub fn from_hex(hex_digest: String) -> Result<Self, AirShipError> {
        if hex_digest.len() != FINGERPRINT_HEX_LENGTH {
            return Err(AirShipError::InvalidFingerprintLength {
                actual_length: hex_digest.len(),
            });
        }

        let all_hex_characters = hex_digest.chars().all(validate_hex_character);
        if !all_hex_characters {
            return Err(AirShipError::InvalidIdentifier {
                reason: "Fingerprint contains non-hexadecimal characters".to_string(),
            });
        }

        Ok(Self { hex_digest })
    }

    pub fn as_str(&self) -> &str {
        &self.hex_digest
    }
}
