//! Client IP resolution behind trusted proxies.
//!
//! Forwarding headers are only believed when they were written by a proxy we
//! trust. Without that rule any client could send `X-Forwarded-For` and choose
//! the identity that DoS limits, block lists, geo rules and trust are keyed on.
//!
//! The forwarding chain is walked from the nearest hop outwards. Each trusted
//! hop vouches for the address before it; the first untrusted address is the
//! client. `CF-Connecting-IP` / `True-Client-IP` are only used when the walk
//! reaches a Cloudflare address, because any other proxy passes them through
//! unchecked.

use ipnetwork::IpNetwork;
use std::net::IpAddr;
use std::sync::OnceLock;
use tracing::warn;

const PRIVATE: &[&str] = &[
    "127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16",
    "::1/128", "fc00::/7", "fe80::/10",
];

/// Published at https://www.cloudflare.com/ips/
const CLOUDFLARE: &[&str] = &[
    "173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22",
    "141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20",
    "197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13",
    "104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22",
    "2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32",
    "2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32",
];

/// Networks whose forwarding headers are believed.
#[derive(Debug, Default)]
pub struct TrustedProxies {
    networks: Vec<IpNetwork>,
    cloudflare: Vec<IpNetwork>,
}

impl TrustedProxies {
    /// Build from config entries: `"private"`, `"cloudflare"`, an IP or a CIDR.
    pub fn from_entries(entries: &[String]) -> Self {
        let parse = |list: &[&str]| list.iter().filter_map(|n| n.parse().ok()).collect::<Vec<_>>();
        let mut result = Self::default();
        for entry in entries {
            match entry.trim().to_lowercase().as_str() {
                "private" => result.networks.extend(parse(PRIVATE)),
                "cloudflare" => result.cloudflare = parse(CLOUDFLARE),
                other => match other.parse::<IpNetwork>() {
                    Ok(network) => result.networks.push(network),
                    Err(e) => warn!("Ignoring invalid trusted_proxies entry '{}': {}", entry, e),
                },
            }
        }
        result
    }

    fn is_cloudflare(&self, ip: IpAddr) -> bool {
        self.cloudflare.iter().any(|n| n.contains(ip))
    }

    fn is_trusted(&self, ip: IpAddr) -> bool {
        self.is_cloudflare(ip) || self.networks.iter().any(|n| n.contains(ip))
    }

    /// Resolve the client address for a connection from `peer`.
    pub fn resolve(&self, headers: &[(String, String)], peer: IpAddr) -> IpAddr {
        let peer = peer.to_canonical();
        let header_ip = |name: &str| {
            headers
                .iter()
                .find(|(k, _)| k.eq_ignore_ascii_case(name))
                .and_then(|(_, v)| parse_ip(v))
        };

        let forwarded: Vec<&str> = headers
            .iter()
            .filter(|(k, _)| k.eq_ignore_ascii_case("x-forwarded-for"))
            .flat_map(|(_, v)| v.split(','))
            .collect();

        let mut current = peer;
        let mut hops = forwarded.iter().rev();
        loop {
            if !self.is_trusted(current) {
                return current;
            }
            if self.is_cloudflare(current) {
                if let Some(ip) = header_ip("cf-connecting-ip").or_else(|| header_ip("true-client-ip")) {
                    return ip;
                }
            }
            match hops.next().map(|hop| parse_ip(hop)) {
                Some(Some(ip)) => current = ip,
                // A malformed entry ends the chain: nothing before it is vouched for
                Some(None) => return current,
                None => break,
            }
        }

        // Every hop was trusted. A proxy that sets only X-Real-IP is the last case.
        if forwarded.is_empty() {
            if let Some(ip) = header_ip("x-real-ip") {
                return ip;
            }
        }
        current
    }
}

fn parse_ip(value: &str) -> Option<IpAddr> {
    let value = value.trim();
    value
        .parse::<IpAddr>()
        .or_else(|_| value.parse::<std::net::SocketAddr>().map(|s| s.ip()))
        .ok()
        .map(|ip| ip.to_canonical())
}

static TRUSTED: OnceLock<TrustedProxies> = OnceLock::new();

/// Set the trusted proxies once at startup.
pub fn init(entries: &[String]) {
    let _ = TRUSTED.set(TrustedProxies::from_entries(entries));
}

/// Resolve the client IP using the configured trusted proxies.
/// Before `init`, no proxy is trusted and the peer address is returned.
pub fn extract_client_ip(headers: &[(String, String)], peer: IpAddr) -> String {
    match TRUSTED.get() {
        Some(trusted) => trusted.resolve(headers, peer).to_string(),
        None => peer.to_canonical().to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn resolve(peer: &str, headers: &[(&str, &str)]) -> String {
        let headers: Vec<_> = headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
        TrustedProxies::from_entries(&["private".into(), "cloudflare".into()])
            .resolve(&headers, peer.parse().unwrap())
            .to_string()
    }

    #[test]
    fn direct_client_cannot_spoof() {
        for header in ["x-forwarded-for", "cf-connecting-ip", "true-client-ip", "x-real-ip"] {
            assert_eq!(resolve("198.51.100.7", &[(header, "1.2.3.4")]), "198.51.100.7");
        }
    }

    #[test]
    fn proxy_appended_address_wins_over_client_supplied_prefix() {
        assert_eq!(resolve("10.0.0.5", &[("x-forwarded-for", "1.2.3.4, 198.51.100.7")]), "198.51.100.7");
        // A load balancer forwards CF-Connecting-IP untouched, so it is not believed
        assert_eq!(
            resolve("10.0.0.5", &[("cf-connecting-ip", "1.2.3.4"), ("x-forwarded-for", "198.51.100.7")]),
            "198.51.100.7"
        );
    }

    #[test]
    fn cloudflare_header_is_used_through_an_internal_hop() {
        let cf = [("cf-connecting-ip", "198.51.100.7")];
        assert_eq!(resolve("173.245.48.9", &cf), "198.51.100.7");
        assert_eq!(
            resolve("10.0.0.5", &[cf[0], ("x-forwarded-for", "1.2.3.4, 173.245.48.9")]),
            "198.51.100.7"
        );
    }

    #[test]
    fn real_ip_and_malformed_values() {
        assert_eq!(resolve("127.0.0.1", &[("x-real-ip", "198.51.100.7")]), "198.51.100.7");
        assert_eq!(resolve("127.0.0.1", &[("x-forwarded-for", "nonsense")]), "127.0.0.1");
        assert_eq!(resolve("::ffff:198.51.100.7", &[]), "198.51.100.7");
    }
}
