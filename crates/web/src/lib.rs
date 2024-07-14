use axum::Router;
use cf_core::AppState;

pub fn routes(state: AppState) -> Router {
    Router::new().with_state(state)
}
