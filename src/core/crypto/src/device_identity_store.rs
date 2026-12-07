use airship_primitives::errors::AirShipError;

use crate::identity::PersistentDeviceIdentity;

pub trait DeviceIdentityStore: Send + Sync {
    fn load_or_create_identity(
        &self,
        default_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError>;

    fn update_display_alias(
        &self,
        updated_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError>;

    fn update_avatar_emoji(
        &self,
        updated_emoji: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError>;

    fn regenerate_identity(
        &self,
        default_alias: &str,
    ) -> Result<PersistentDeviceIdentity, AirShipError>;
}
