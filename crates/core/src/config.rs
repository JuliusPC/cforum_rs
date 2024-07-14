use std::env;
use std::net::SocketAddr;

#[derive(Clone, Debug)]
pub struct Config {
    pub db_url: String,
    pub max_db_connections: u32,
    pub bind: SocketAddr,
}

#[derive(thiserror::Error, Debug)]
pub enum ConfigError {
    #[error("could not parse port: {0}")]
    Port(std::num::ParseIntError),

    #[error("could not parse listener: {0}")]
    ListenerError(std::net::AddrParseError),

    #[error("could not parse max db connections: {0}")]
    MaxConnections(std::num::ParseIntError),
}

pub fn from_env() -> Result<Config, ConfigError> {
    let port = env::var("PORT")
        .unwrap_or_else(|_| "4001".to_owned())
        .parse::<u16>()
        .map_err(ConfigError::Port)?;

    let max_db_connections = env::var("MAX_DB_CONNECTIONS")
        .unwrap_or_else(|_| "40".to_owned())
        .parse::<u32>()
        .map_err(ConfigError::MaxConnections)?;

    Ok(Config {
        db_url: env::var("DATABASE_URL")
            .ok()
            .unwrap_or_else(|| "postgresql://localhost/cforum_dev".to_owned()),
        max_db_connections,
        bind: format!("{}:{port}", env::var("LISTEN").unwrap_or_else(|_| "127.0.0.1".into()))
            .parse()
            .map_err(ConfigError::ListenerError)?,
    })
}
