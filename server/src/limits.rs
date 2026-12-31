//! Keeps anyone from knocking too often. Counts live in memory, which is enough for one server.

use std::{
    collections::HashMap,
    sync::Mutex,
    time::{Duration, Instant},
};

use crate::{Reply, problem::problem};

#[derive(Default)]
pub struct Limits(Mutex<HashMap<String, (Instant, Duration, u32)>>);

impl Limits {
    /// Counts one more knock for `key`, and refuses past `most` in `within`.
    pub fn knock(&self, key: String, most: u32, within: Duration) -> Reply<()> {
        let mut all = self.0.lock().unwrap();
        if all.len() > 50_000 {
            all.retain(|_, (since, window, _)| since.elapsed() < *window);
        }
        let seen = all.entry(key).or_insert((Instant::now(), within, 0));
        if seen.0.elapsed() >= seen.1 {
            *seen = (Instant::now(), within, 0);
        }
        seen.2 += 1;
        if seen.2 > most {
            let wait = (seen.1.saturating_sub(seen.0.elapsed()).as_secs() / 60 + 1).max(1);
            return Err(problem(
                429,
                "too_often",
                format!(
                    "That’s too many tries. Wait {wait} minute{}, then try again.",
                    if wait == 1 { "" } else { "s" }
                ),
            ));
        }
        Ok(())
    }
}

#[test]
fn stops_after_the_last_allowed_try() {
    let l = Limits::default();
    for _ in 0..3 {
        l.knock("a".into(), 3, Duration::from_secs(60)).unwrap();
    }
    assert_eq!(
        l.knock("a".into(), 3, Duration::from_secs(60))
            .unwrap_err()
            .status,
        429
    );
    l.knock("b".into(), 3, Duration::from_secs(60)).unwrap();
    l.knock("c".into(), 1, Duration::ZERO).unwrap();
    l.knock("c".into(), 1, Duration::ZERO).unwrap();
}
