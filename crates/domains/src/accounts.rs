use std::fmt::Debug;
use std::sync::LazyLock;

use cf_core::CoreError;
use jiff_sqlx::DateTime;
use sqlx::PgPool;
use tokio::time::Instant;

mod authentication;
pub use authentication::MIN_FAILED_LOGIN_DURATION;

// DO NOT DERIVE DEBUG! encrypted_password and the tokens should never be in the logs
#[derive(Clone, sqlx::FromRow)]
pub struct User {
    pub user_id: i64,
    pub username: String,
    pub email: Option<String>,
    pub unconfirmed_email: Option<String>,
    pub admin: bool,
    pub active: bool,
    pub encrypted_password: String,
    pub remember_created_at: Option<DateTime>,
    pub reset_password_token: Option<String>,
    pub reset_password_sent_at: Option<DateTime>,
    pub confirmation_token: Option<String>,
    pub confirmed_at: Option<DateTime>,
    pub confirmation_sent_at: Option<DateTime>,

    pub created_at: DateTime,
    pub updated_at: DateTime,

    pub authentication_token: Option<String>,
    pub avatar_file_name: Option<String>,
    pub avatar_content_type: Option<String>,
    pub avatar_file_size: Option<i32>,
    pub avatar_updated_at: Option<DateTime>,

    pub score: i32,
    pub activity: i32,

    pub confirmation_captcha: Option<String>,
    pub last_visit: Option<DateTime>,
    pub inactivity_notification_sent_at: Option<DateTime>,
}

impl Debug for User {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("User")
            .field("user_id", &self.user_id)
            .field("username", &self.username)
            .field("email", &self.email)
            .field("unconfirmed_email", &self.unconfirmed_email)
            .field("admin", &self.admin)
            .field("active", &self.active)
            .field("remember_created_at", &self.remember_created_at)
            .field("reset_password_sent_at", &self.reset_password_sent_at)
            .field("confirmed_at", &self.confirmed_at)
            .field("confirmation_sent_at", &self.confirmation_sent_at)
            .field("created_at", &self.created_at)
            .field("updated_at", &self.updated_at)
            .field("avatar_file_name", &self.avatar_file_name)
            .field("avatar_content_type", &self.avatar_content_type)
            .field("avatar_file_size", &self.avatar_file_size)
            .field("avatar_updated_at", &self.avatar_updated_at)
            .field("score", &self.score)
            .field("activity", &self.activity)
            .field("last_visit", &self.last_visit)
            .field("inactivity_notification_sent_at", &self.inactivity_notification_sent_at)
            .finish()
    }
}

pub fn init() {
    LazyLock::force(&authentication::DUMMY_HASH);
}

pub async fn authenticate_user(login: &str, password: &str, db: &PgPool) -> Result<User, CoreError> {
    let deadline = Instant::now() + authentication::MIN_FAILED_LOGIN_DURATION;

    let result = authentication::verify_user(login, password, db).await;

    if result.is_err() {
        tokio::time::sleep_until(deadline).await;
    }

    result
}
