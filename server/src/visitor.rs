//! Where a request comes from, as far as limits are concerned.

use std::net::{IpAddr, Ipv6Addr};

use axum::http::HeaderMap;

/// Cloudflare's own addresses, from https://www.cloudflare.com/ips/ (December 2026). They rarely change.
/// Should one be missing here, its visitors share one limit until it's added.
const CLOUDFLARE: [&str; 22] = [
    "173.245.48.0/20",
    "103.21.244.0/22",
    "103.22.200.0/22",
    "103.31.4.0/22",
    "141.101.64.0/18",
    "108.162.192.0/18",
    "190.93.240.0/20",
    "188.114.96.0/20",
    "197.234.240.0/22",
    "198.41.128.0/17",
    "162.158.0.0/15",
    "104.16.0.0/13",
    "104.24.0.0/14",
    "172.64.0.0/13",
    "131.0.72.0/22",
    "2400:cb00::/32",
    "2606:4700::/32",
    "2803:f800::/32",
    "2405:b500::/32",
    "2405:8100::/32",
    "2a06:98c0::/29",
    "2c0f:f248::/32",
];

/// The visitor's address, behind a proxy of ours and perhaps behind Cloudflare too.
pub fn address(headers: &HeaderMap) -> Option<IpAddr> {
    let read = |name: &str| headers.get(name).and_then(|v| v.to_str().ok());
    // The last hop is the one our own proxy added. Earlier ones can be made up.
    let hop = read("x-forwarded-for")?
        .rsplit(',')
        .next()?
        .trim()
        .parse()
        .ok()?;
    if from_cloudflare(hop) {
        // Only Cloudflare is believed about who is behind it. Anyone else can send this header too.
        return read("cf-connecting-ip")
            .and_then(|v| v.trim().parse().ok())
            .or(Some(hop));
    }
    Some(hop)
}

/// One household or server gets a whole /64 of IPv6 addresses, so limits count those as one.
pub fn neighbourhood(ip: IpAddr) -> String {
    match ip.to_canonical() {
        IpAddr::V4(ip) => ip.to_string(),
        IpAddr::V6(ip) => Ipv6Addr::from(u128::from(ip) & (u128::MAX << 64)).to_string(),
    }
}

fn from_cloudflare(ip: IpAddr) -> bool {
    CLOUDFLARE.iter().any(|range| {
        let (net, bits) = range.split_once('/').expect("a range");
        let bits: u32 = bits.parse().expect("a number");
        match (ip.to_canonical(), net.parse().expect("an address")) {
            (IpAddr::V4(a), IpAddr::V4(n)) => (u32::from(a) ^ u32::from(n)) >> (32 - bits) == 0,
            (IpAddr::V6(a), IpAddr::V6(n)) => (u128::from(a) ^ u128::from(n)) >> (128 - bits) == 0,
            _ => false,
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn came(hops: &str, behind: Option<&str>) -> Option<String> {
        let mut h = HeaderMap::new();
        h.insert("x-forwarded-for", hops.parse().unwrap());
        if let Some(ip) = behind {
            h.insert("cf-connecting-ip", ip.parse().unwrap());
        }
        address(&h).map(neighbourhood)
    }

    #[test]
    fn finds_visitors_behind_cloudflare() {
        assert_eq!(
            came("198.51.100.7, 172.67.1.2", Some("198.51.100.7")).unwrap(),
            "198.51.100.7"
        );
        assert_eq!(
            came("2606:4700::1", Some("2001:db8:1:2:3:4:5:6")).unwrap(),
            "2001:db8:1:2::"
        );
        assert_eq!(
            came("::ffff:104.16.0.1", Some("198.51.100.7")).unwrap(),
            "198.51.100.7"
        );
        assert_eq!(came("104.16.0.1", None).unwrap(), "104.16.0.1");
    }

    #[test]
    fn believes_nobody_else() {
        assert_eq!(
            came("203.0.113.9", Some("198.51.100.7")).unwrap(),
            "203.0.113.9"
        );
        assert_eq!(
            came("104.16.0.1, 203.0.113.9", Some("198.51.100.7")).unwrap(),
            "203.0.113.9"
        );
        assert_eq!(
            came("172.72.0.1", Some("198.51.100.7")).unwrap(),
            "172.72.0.1",
            "just past 172.64.0.0/13"
        );
        assert_eq!(came("nonsense", Some("198.51.100.7")), None);
    }
}
