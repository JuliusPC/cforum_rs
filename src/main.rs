use cf_core::AppState;
use jiff::SignedDuration;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    dotenvy::dotenv().ok();

    cf_domains::init();

    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let state = AppState::new().await?;

    sqlx::migrate!().run(&state.pool).await?;

    let registry = cf_jobs::Registry::new(state.pool.clone(), state.clone())
        .timezone("Europe/Berlin")
        .queue("default", 4)
        .queue("mailers", 2);

    let handle = registry.start().await?;

    let listener = tokio::net::TcpListener::bind(state.config.bind).await?;
    tracing::info!("🚀 cforum listening on http://{}", listener.local_addr()?);

    let app = cf_web::routes(state);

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
