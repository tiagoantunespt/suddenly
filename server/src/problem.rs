//! What went wrong, in words a person can act on.

use axum::{
    Json,
    extract::{FromRequest, rejection::JsonRejection},
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde_json::json;

#[derive(Debug)]
pub struct Problem {
    pub status: StatusCode,
    pub code: &'static str,
    pub message: String,
}

pub fn problem(status: u16, code: &'static str, message: impl Into<String>) -> Problem {
    Problem {
        status: StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
        code,
        message: message.into(),
    }
}

pub fn missing(what: &str) -> Problem {
    problem(404, "missing", format!("{what} isn’t here."))
}

impl IntoResponse for Problem {
    fn into_response(self) -> Response {
        (
            self.status,
            Json(json!({ "error": { "code": self.code, "message": self.message } })),
        )
            .into_response()
    }
}

/// A JSON body, refused in our own words when it doesn’t fit.
#[derive(FromRequest)]
#[from_request(via(axum::Json), rejection(Problem))]
pub struct Body<T>(pub T);

impl From<JsonRejection> for Problem {
    fn from(e: JsonRejection) -> Self {
        match e.status().as_u16() {
            413 => problem(413, "too_big", "That’s too much to send at once."),
            _ => {
                tracing::debug!("{e}");
                problem(
                    400,
                    "garbled",
                    "That request is missing something, or has something in it that doesn’t belong.",
                )
            }
        }
    }
}

fn broken(e: impl std::fmt::Debug) -> Problem {
    tracing::error!("{e:?}");
    problem(
        500,
        "broken",
        "Something broke on our side. Try again in a moment.",
    )
}

impl From<sqlx::Error> for Problem {
    fn from(e: sqlx::Error) -> Self {
        broken(e)
    }
}
impl From<anyhow::Error> for Problem {
    fn from(e: anyhow::Error) -> Self {
        broken(e)
    }
}
impl From<std::io::Error> for Problem {
    fn from(e: std::io::Error) -> Self {
        broken(e)
    }
}
impl From<serde_json::Error> for Problem {
    fn from(e: serde_json::Error) -> Self {
        broken(e)
    }
}
impl From<tokio::task::JoinError> for Problem {
    fn from(e: tokio::task::JoinError) -> Self {
        broken(e)
    }
}
