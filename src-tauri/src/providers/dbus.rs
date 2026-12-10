use tokio::sync::OnceCell;
use zbus::Connection;

use crate::error::AppError;

static SYSTEM: OnceCell<Connection> = OnceCell::const_new();
static SESSION: OnceCell<Connection> = OnceCell::const_new();

pub async fn system() -> Result<&'static Connection, AppError> {
    SYSTEM
        .get_or_try_init(|| async { Connection::system().await.map_err(AppError::from) })
        .await
}

pub async fn session() -> Result<&'static Connection, AppError> {
    SESSION
        .get_or_try_init(|| async { Connection::session().await.map_err(AppError::from) })
        .await
}
