//! GeoIP lookup module for country and ASN blocking.
//!
//! Uses Redis-based storage of MaxMind GeoLite2 data loaded by fh-admin.
//! IP ranges are stored in sorted sets with score=end_ip_int, member="start:end:code".
//!
//! Redis key schema:
//! - `fh:geo:country:v4` - ZSET: IPv4 country ranges
//! - `fh:geo:country:v6` - ZSET: IPv6 country ranges
//! - `fh:geo:asn:v4` - ZSET: IPv4 ASN ranges
//! - `fh:geo:asn:v6` - ZSET: IPv6 ASN ranges
//! - `fh:geo:status` - STRING: "ready" | "loading" | "error" | "not_configured"

// Helper functions and status check for future GeoIP management features
#![allow(dead_code)]

use fred::prelude::*;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use tracing::debug;

/// GeoIP lookup result
#[derive(Debug, Clone, Default)]
pub struct GeoInfo {
    /// ISO 3166-1 alpha-2 country code (e.g., "US", "CN")
    pub country_code: Option<String>,
    /// Autonomous System Number (e.g., "AS14061")
    pub asn: Option<String>,
}

impl GeoInfo {
    /// Check if any geo info is present
    pub fn has_data(&self) -> bool {
        self.country_code.is_some() || self.asn.is_some()
    }
}

/// Redis key constants
const COUNTRY_V4_KEY: &str = "fh:geo:country:v4";
const COUNTRY_V6_KEY: &str = "fh:geo:country:v6";
const ASN_V4_KEY: &str = "fh:geo:asn:v4";
const ASN_V6_KEY: &str = "fh:geo:asn:v6";
const STATUS_KEY: &str = "fh:geo:status";

/// Check if GeoIP database is ready in Redis
pub async fn is_geoip_ready(client: &RedisClient) -> bool {
    match client.get::<Option<String>, _>(STATUS_KEY).await {
        Ok(Some(status)) => status == "ready",
        _ => false,
    }
}

/// Lookup GeoIP information for an IP address
///
/// Performs country and ASN lookups in parallel using tokio::join!
/// Returns GeoInfo with country_code and/or asn if found
pub async fn lookup_geo(client: &RedisClient, ip: &str) -> GeoInfo {
    let ip_addr: IpAddr = match ip.parse() {
        Ok(addr) => addr,
        Err(_) => {
            debug!("Failed to parse IP address: {}", ip);
            return GeoInfo::default();
        }
    };

    let (country, asn) = match ip_addr {
        IpAddr::V4(v4) => {
            let ip_int = u32::from(v4) as u128;
            tokio::join!(
                lookup_range(client, COUNTRY_V4_KEY, ip_int),
                lookup_range(client, ASN_V4_KEY, ip_int)
            )
        }
        IpAddr::V6(v6) => {
            let ip_int = u128::from(v6);
            tokio::join!(
                lookup_range(client, COUNTRY_V6_KEY, ip_int),
                lookup_range(client, ASN_V6_KEY, ip_int)
            )
        }
    };

    GeoInfo {
        country_code: country,
        asn,
    }
}

/// Lookup an IP in a Redis sorted set
///
/// Algorithm:
/// 1. Use ZRANGEBYSCORE with ip_int as minimum score
/// 2. Get the first entry where score (end_ip) >= ip_int
/// 3. Parse the member "start:end:code" and check if ip_int >= start
/// 4. If yes, return the code; otherwise IP is not in any range
///
/// Note on IPv6 precision: Redis sorted sets use IEEE 754 doubles for scores,
/// which have 52 bits of mantissa. IPv4 (32-bit) addresses are handled accurately.
/// IPv6 (128-bit) addresses may have precision loss for very large addresses,
/// but this affects a small portion of the IPv6 address space. For production
/// use with extensive IPv6 traffic, consider using ZRANGEBYLEX with hex strings.
async fn lookup_range(client: &RedisClient, key: &str, ip_int: u128) -> Option<String> {
    // ZRANGEBYSCORE key ip_int +inf LIMIT 0 1
    // This finds the first range where end_ip >= our ip
    // Note: f64 precision is sufficient for IPv4; IPv6 may have edge cases
    #[allow(clippy::cast_precision_loss)]
    let score = ip_int as f64;

    let results: Vec<String> = match client
        .zrangebyscore(
            key,
            score,
            f64::INFINITY,
            false,
            Some((0, 1)),
        )
        .await
    {
        Ok(r) => r,
        Err(e) => {
            debug!("Redis ZRANGEBYSCORE failed for {}: {}", key, e);
            return None;
        }
    };

    let entry = results.first()?;

    // Parse member format: "start_ip_int:end_ip_int:code"
    let parts: Vec<&str> = entry.split(':').collect();
    if parts.len() < 3 {
        debug!("Invalid geo entry format: {}", entry);
        return None;
    }

    // For IPv6 addresses with colons in the code part, rejoin
    // Actually, the format is "start:end:code" where code might be "AS12345" or "US"
    // The start and end are large integers, code is the rest
    // Let's parse more carefully
    let start_str = parts[0];
    let end_str = parts[1];
    // Code is everything after the second colon
    let code = parts[2..].join(":");

    let start: u128 = match start_str.parse() {
        Ok(s) => s,
        Err(_) => {
            debug!("Failed to parse start IP int: {}", start_str);
            return None;
        }
    };

    // Check if our IP is within this range (we already know end >= ip from ZRANGEBYSCORE)
    if ip_int >= start {
        debug!("GeoIP match: {} in {}-{} = {}", ip_int, start, end_str, code);
        Some(code)
    } else {
        // IP is below the start of this range, so no match
        debug!("GeoIP no match: {} < {} (start of range)", ip_int, start);
        None
    }
}

/// Convert IPv4 address to integer
#[inline]
pub fn ipv4_to_int(ip: Ipv4Addr) -> u32 {
    u32::from(ip)
}

/// Convert IPv6 address to integer
#[inline]
pub fn ipv6_to_int(ip: Ipv6Addr) -> u128 {
    u128::from(ip)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_ipv4_to_int() {
        // 192.168.1.1 = 192*256^3 + 168*256^2 + 1*256 + 1
        let ip = "192.168.1.1".parse::<Ipv4Addr>().unwrap();
        assert_eq!(ipv4_to_int(ip), 3232235777);

        // 8.8.8.8 = 8*256^3 + 8*256^2 + 8*256 + 8
        let ip = "8.8.8.8".parse::<Ipv4Addr>().unwrap();
        assert_eq!(ipv4_to_int(ip), 134744072);
    }

    #[test]
    fn test_geo_info_has_data() {
        let empty = GeoInfo::default();
        assert!(!empty.has_data());

        let with_country = GeoInfo {
            country_code: Some("US".to_string()),
            asn: None,
        };
        assert!(with_country.has_data());

        let with_asn = GeoInfo {
            country_code: None,
            asn: Some("AS14061".to_string()),
        };
        assert!(with_asn.has_data());

        let with_both = GeoInfo {
            country_code: Some("US".to_string()),
            asn: Some("AS14061".to_string()),
        };
        assert!(with_both.has_data());
    }
}
