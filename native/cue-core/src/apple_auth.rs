use serde::Deserialize;
use stremio_core::types::api::AuthRequest;

/// Never Debug/Serialize credentials into diagnostics or published snapshots.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AppleCredentials {
    pub token: String,
    pub sub: String,
    pub email: String,
    pub name: String,
}
impl AppleCredentials {
    pub fn valid(&self) -> bool {
        !self.token.is_empty()
            && !self.sub.is_empty()
            && [
                (&self.token, 16384),
                (&self.sub, 512),
                (&self.email, 512),
                (&self.name, 1024),
            ]
            .into_iter()
            .all(|(value, limit)| value.len() <= limit && !value.chars().any(char::is_control))
    }
    pub fn request(self) -> AuthRequest {
        AuthRequest::Apple {
            token: self.token,
            sub: self.sub,
            email: self.email,
            name: self.name,
        }
    }
}
