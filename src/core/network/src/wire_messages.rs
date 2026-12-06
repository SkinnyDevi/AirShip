use airship_primitives::errors::AirShipError;
use serde::{Deserialize, Serialize};

use crate::wire_protocol::{WireFrame, WireFrameKind};

pub const WIRE_CANCELLED_BY_SENDER_MESSAGE: &str = "Transfer cancelled by sender";
pub const DEFAULT_MIME_TYPE: &str = "application/octet-stream";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireManifestItem {
    pub id: String,
    pub name: String,
    pub byte_size: u64,
    #[serde(default = "default_mime_type")]
    pub mime_type: String,
    #[serde(default)]
    pub is_text_snippet: bool,
    #[serde(default)]
    pub sha256_hex: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WirePackageManifest {
    pub package_id: String,
    pub sender_id: String,
    #[serde(default)]
    pub sender_alias: String,
    #[serde(default)]
    pub sender_fingerprint: String,
    pub items: Vec<WireManifestItem>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireStatusPayload {
    pub status: u16,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireItemRequestPayload {
    pub item_ids: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireItemHeaderPayload {
    pub item_id: String,
    pub byte_size: u64,
    pub sha256_hex: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireItemCompletePayload {
    pub item_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireReasonPayload {
    pub reason: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireErrorPayload {
    pub message: String,
}

fn default_mime_type() -> String {
    DEFAULT_MIME_TYPE.to_string()
}

pub fn encode_json_frame<T: Serialize>(
    frame_kind: WireFrameKind,
    payload: &T,
) -> Result<WireFrame, AirShipError> {
    let payload_bytes =
        serde_json::to_vec(payload).map_err(|error| AirShipError::InvalidPayload {
            message: format!("Failed encoding wire payload: {error}"),
        })?;

    WireFrame::new(frame_kind, payload_bytes)
}

pub fn decode_json_payload<T: for<'de> Deserialize<'de>>(
    frame: &WireFrame,
) -> Result<T, AirShipError> {
    serde_json::from_slice(frame.payload_bytes()).map_err(|error| AirShipError::InvalidPayload {
        message: format!("Failed decoding wire payload: {error}"),
    })
}

pub fn decode_rejection_reason(frame: &WireFrame) -> String {
    if let Ok(parsed) = serde_json::from_slice::<WireReasonPayload>(frame.payload_bytes()) {
        return parsed.reason;
    }

    let fallback = String::from_utf8_lossy(frame.payload_bytes())
        .trim()
        .to_string();
    if fallback.is_empty() {
        "Declined by recipient".to_string()
    } else {
        fallback
    }
}

pub fn decode_error_message(frame: &WireFrame) -> String {
    if let Ok(parsed) = serde_json::from_slice::<WireErrorPayload>(frame.payload_bytes()) {
        return parsed.message;
    }

    if let Ok(reason_payload) = serde_json::from_slice::<WireReasonPayload>(frame.payload_bytes()) {
        return reason_payload.reason;
    }

    String::from_utf8_lossy(frame.payload_bytes())
        .trim()
        .to_string()
}
