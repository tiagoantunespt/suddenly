//! Sends sign-in codes. Without a mail server they only go to the log.

use lettre::{
    AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor,
    message::{Mailbox, header::ContentType},
};

use std::sync::Arc;

use crate::{App, Reply, config::Config, problem::problem};

pub struct Mailer {
    smtp: Option<AsyncSmtpTransport<Tokio1Executor>>,
    from: Mailbox,
}

impl Mailer {
    pub fn new(c: &Config) -> anyhow::Result<Mailer> {
        Ok(Mailer {
            smtp: c
                .smtp_url
                .as_deref()
                .map(|u| AsyncSmtpTransport::<Tokio1Executor>::from_url(u).map(|b| b.build()))
                .transpose()?,
            from: c.mail_from.parse()?,
        })
    }

    pub fn is_set_up(&self) -> bool {
        self.smtp.is_some()
    }

    /// `password` is true when the code is for choosing one.
    pub async fn code(&self, to: &str, code: &str, password: bool) -> Reply<()> {
        let Some(smtp) = &self.smtp else {
            tracing::warn!(
                "No mail server is set up (SMTP_URL), so this code was not sent: {code}"
            );
            return Ok(());
        };
        let address: Mailbox = to
            .parse()
            .map_err(|_| problem(400, "bad_email", "That doesn’t look like an email address."))?;
        let mail = Message::builder()
            .from(self.from.clone())
            .to(address)
            .subject(format!("{code} is your Suddenly code"))
            .header(ContentType::TEXT_PLAIN)
            .body(format!("Type this code to {}:\n\n    {code}\n\nIt works for ten minutes, once.\n\nIf you didn’t ask for it, ignore this, and don’t give the code to anyone. Nothing happens without it.\n", if password { "choose your Suddenly password" } else { "sign in to Suddenly" }))
            .map_err(anyhow::Error::from)?;
        smtp.send(mail).await.map_err(|e| {
            tracing::error!("mail: {e}");
            problem(
                502,
                "mail",
                "The code couldn’t be sent. Try again in a moment.",
            )
        })?;
        Ok(())
    }
}

/// Lets people know that a way into their account has changed.
pub fn tell(app: &Arc<App>, to: String, subject: &str, what: String) {
    let body = format!(
        "{what}\n\nIf that was you, there is nothing to do.\n\nIf it wasn’t, choose a new password now, which signs out everything else:\n\n    {}/signin\n",
        app.config.public_url
    );
    post(app, to, subject.to_owned(), body);
}

/// Goes out on its own; nobody waits for it.
pub fn post(app: &Arc<App>, to: String, subject: String, body: String) {
    let app = app.clone();
    tokio::spawn(async move {
        let Some(smtp) = &app.mail.smtp else { return };
        let sent = async {
            smtp.send(
                Message::builder()
                    .from(app.mail.from.clone())
                    .to(to.parse()?)
                    .subject(subject)
                    .header(ContentType::TEXT_PLAIN)
                    .body(body)?,
            )
            .await?;
            anyhow::Ok(())
        };
        if let Err(e) = sent.await {
            tracing::error!("mail: {e}");
        }
    });
}
