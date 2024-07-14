use axum::Router;
use jiff::SignedDuration;
use sqlx::PgPool;
use sqlx::postgres::PgPoolOptions;

mod config;

#[derive(Debug, Clone)]
struct AppState {
    pool: PgPool,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    dotenvy::dotenv().ok();

    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let config = config::from_env()?;

    let pool = PgPoolOptions::new()
        .max_connections(config.max_db_connections)
        .connect(&config.db_url)
        .await?;

    sqlx::migrate!().run(&pool).await?;

    let state = AppState { pool };

    let registry = cf_jobs::Registry::new(state.pool.clone(), state)
        .timezone("Europe/Berlin")
        .queue("default", 4)
        .queue("mailers", 2);

    let handle = registry.start().await?;

    let listener = tokio::net::TcpListener::bind(config.bind).await?;
    tracing::info!("🚀 cforum listening on {}", listener.local_addr()?);

    let app = Router::new();

    let rslt = axum::serve(listener, app.into_make_service_with_connect_info::<std::net::SocketAddr>())
        .with_graceful_shutdown(shutdown())
        .await;

    handle.shutdown(SignedDuration::from_secs(20)).await;

    rslt?;

    Ok(())
}

async fn shutdown() {
    let ctrl_c = async {
        tokio::signal::ctrl_c().await.expect("install Ctrl-C handler");
    };

    let terminate = async {
        tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
            .expect("install SIGTERM handler")
            .recv()
            .await;
    };

    tokio::select! { () = ctrl_c => {}, () = terminate => {} }
}
