use std::io::{ErrorKind, Read};
use std::net::TcpStream;
use std::time::Duration;

use airship_primitives::errors::AirShipError;

use crate::constants::{
    SOCKET_POLL_INTERVAL_MS, STREAM_IO_TIMEOUT_SECONDS, WIRE_HEADER_BYTE_LENGTH,
};
use crate::wire_messages::{WireErrorPayload, WireReasonPayload, encode_json_frame};
use crate::wire_protocol::{WireFrame, WireFrameKind, decode_wire_header};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PollFrameOutcome {
    Timeout,
    Eof,
    Frame(WireFrame),
}

fn is_timeout_error(error: &std::io::Error) -> bool {
    matches!(error.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock)
}

fn map_network_io_error(context_label: &str, error: std::io::Error) -> AirShipError {
    AirShipError::NetworkFailure {
        message: format!("{context_label}: {error}"),
    }
}

pub fn set_poll_read_timeout(stream: &TcpStream) -> Result<(), AirShipError> {
    let poll_duration = Some(Duration::from_millis(SOCKET_POLL_INTERVAL_MS));
    stream
        .set_read_timeout(poll_duration)
        .map_err(|error| map_network_io_error("Failed setting poll read timeout", error))
}

pub fn set_full_read_timeout(stream: &TcpStream) -> Result<(), AirShipError> {
    let full_duration = Some(Duration::from_secs(STREAM_IO_TIMEOUT_SECONDS));
    stream
        .set_read_timeout(full_duration)
        .map_err(|error| map_network_io_error("Failed setting full read timeout", error))
}

pub fn configure_stream_timeouts(stream: &TcpStream) -> Result<(), AirShipError> {
    let timeout = Some(Duration::from_secs(STREAM_IO_TIMEOUT_SECONDS));
    stream
        .set_nonblocking(false)
        .map_err(|error| map_network_io_error("Failed setting blocking mode", error))?;
    let _ = stream.set_nodelay(true);
    stream
        .set_read_timeout(timeout)
        .map_err(|error| map_network_io_error("Failed setting read timeout", error))?;
    stream
        .set_write_timeout(timeout)
        .map_err(|error| map_network_io_error("Failed setting write timeout", error))
}

fn read_remaining_frame(
    stream: &mut TcpStream,
    first_byte: u8,
) -> Result<PollFrameOutcome, AirShipError> {
    set_full_read_timeout(stream)?;
    let mut rest_header = [0u8; WIRE_HEADER_BYTE_LENGTH - 1];
    stream
        .read_exact(&mut rest_header)
        .map_err(|error| map_network_io_error("Failed reading frame header", error))?;
    let full_header = [
        first_byte,
        rest_header[0],
        rest_header[1],
        rest_header[2],
        rest_header[3],
    ];

    let (frame_kind, payload_length) = decode_wire_header(full_header)?;
    let mut payload_bytes = vec![0u8; payload_length];

    if payload_length > 0 {
        stream
            .read_exact(&mut payload_bytes)
            .map_err(|error| map_network_io_error("Failed reading frame payload", error))?;
    }

    let frame = WireFrame::new(frame_kind, payload_bytes)?;
    Ok(PollFrameOutcome::Frame(frame))
}

pub fn poll_next_frame(stream: &mut TcpStream) -> Result<PollFrameOutcome, AirShipError> {
    set_poll_read_timeout(stream)?;
    let mut first_byte = [0u8; 1];
    match stream.read(&mut first_byte) {
        Ok(0) => Ok(PollFrameOutcome::Eof),
        Ok(_) => read_remaining_frame(stream, first_byte[0]),
        Err(error) if is_timeout_error(&error) => Ok(PollFrameOutcome::Timeout),
        Err(error) => Err(map_network_io_error("Failed polling frame stream", error)),
    }
}

pub fn send_error_frame_ignoring_io(stream: &mut TcpStream, message: &str) {
    let payload = WireErrorPayload {
        message: message.to_string(),
    };

    if let Ok(frame) = encode_json_frame(WireFrameKind::TransferError, &payload) {
        let _ = frame.write_to_stream(stream);
    }
}

pub fn send_rejection_frame_ignoring_io(stream: &mut TcpStream, reason: &str) {
    let payload = WireReasonPayload {
        reason: reason.to_string(),
    };

    if let Ok(frame) = encode_json_frame(WireFrameKind::TransferRejected, &payload) {
        let _ = frame.write_to_stream(stream);
    }
}
