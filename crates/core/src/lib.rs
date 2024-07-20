use sqlx::PgPool;
use sqlx::postgres::PgPoolOptions;

pub mod config;

#[derive(thiserror::Error, Debug)]
pub enum CoreError {
    #[error("config error: {0}")]
    Config(#[from] config::ConfigError),

    #[error("sqlx error: {0}")]
    Sqlx(#[from] sqlx::Error),

    #[error("Authentication failed!")]
    AuthenticationFailed,

    #[error("general error: {0}")]
    General(String),
}

#[derive(Debug, Clone)]
pub struct AppState {
    pub pool: PgPool,
    pub config: config::Config,
}

impl AppState {
    pub async fn new() -> Result<Self, CoreError> {
        let config = config::from_env()?;

        let pool = PgPoolOptions::new()
            .max_connections(config.max_db_connections)
            .connect(&config.db_url)
            .await?;

        Ok(Self { pool, config })
    }
}
