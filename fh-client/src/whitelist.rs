//! Global whitelist module for IP/CIDR allowlisting.
//!
//! Whitelisted IPs/CIDRs bypass ALL blocking functionality:
//! - IP blocklist (exact, CIDR, session blocks)
//! - Bot protection
//! - Auto-block
//!
//! Whitelist is checked BEFORE any blocking logic.

use ipnetwork::IpNetwork;
use std::collections::HashSet;
use std::net::IpAddr;
use tracing::{debug, info, warn};

/// Global whitelist for a tenant
#[derive(Debug)]
pub struct GlobalWhitelist {
    /// Exact IP whitelist (O(1) lookup via HashSet)
    exact_ips: HashSet<IpAddr>,

    /// CIDR ranges whitelist
    cidr_ranges: Vec<IpNetwork>,
}

impl GlobalWhitelist {
    /// Create a new empty whitelist
    pub fn new() -> Self {
        Self {
            exact_ips: HashSet::new(),
            cidr_ranges: Vec::new(),
        }
    }

    /// Load whitelist from Redis entries
    /// Entries are in format: "ip:192.168.1.100" or "cidr:10.0.0.0/8"
    pub fn from_entries(entries: Vec<String>) -> Self {
        let mut exact_ips = HashSet::new();
        let mut cidr_ranges = Vec::new();

        for entry in entries {
            if let Some(value) = entry.strip_prefix("ip:") {
                match value.parse::<IpAddr>() {
                    Ok(ip) => {
                        exact_ips.insert(ip);
                    }
                    Err(e) => {
                        warn!("Invalid IP in whitelist '{}': {}", value, e);
                    }
                }
            } else if let Some(value) = entry.strip_prefix("cidr:") {
                match value.parse::<IpNetwork>() {
                    Ok(network) => {
                        cidr_ranges.push(network);
                    }
                    Err(e) => {
                        warn!("Invalid CIDR in whitelist '{}': {}", value, e);
                    }
                }
            } else {
                warn!("Unknown whitelist entry format: {}", entry);
            }
        }

        if !exact_ips.is_empty() || !cidr_ranges.is_empty() {
            info!(
                "Loaded whitelist: {} IPs, {} CIDR ranges",
                exact_ips.len(),
                cidr_ranges.len()
            );
        }

        Self {
            exact_ips,
            cidr_ranges,
        }
    }

    /// Check if an IP is whitelisted
    pub fn is_whitelisted(&self, ip: &str) -> bool {
        // Parse the IP address
        let ip_addr = match ip.parse::<IpAddr>() {
            Ok(addr) => addr,
            Err(_) => {
                // Invalid IP format, not whitelisted
                return false;
            }
        };

        // Fast path: exact IP match (O(1))
        if self.exact_ips.contains(&ip_addr) {
            debug!("IP {} is whitelisted (exact match)", ip);
            return true;
        }

        // Slow path: CIDR range check
        for network in &self.cidr_ranges {
            if network.contains(ip_addr) {
                debug!("IP {} is whitelisted (CIDR: {})", ip, network);
                return true;
            }
        }

        false
    }

    /// Check if whitelist is empty
    pub fn is_empty(&self) -> bool {
        self.exact_ips.is_empty() && self.cidr_ranges.is_empty()
    }

    /// Get count of exact IPs
    pub fn ip_count(&self) -> usize {
        self.exact_ips.len()
    }

    /// Get count of CIDR ranges
    pub fn cidr_count(&self) -> usize {
        self.cidr_ranges.len()
    }
}

impl Default for GlobalWhitelist {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_empty_whitelist() {
        let whitelist = GlobalWhitelist::new();
        assert!(!whitelist.is_whitelisted("192.168.1.1"));
        assert!(whitelist.is_empty());
    }

    #[test]
    fn test_exact_ip_whitelist() {
        let entries = vec![
            "ip:192.168.1.100".to_string(),
            "ip:10.0.0.1".to_string(),
        ];
        let whitelist = GlobalWhitelist::from_entries(entries);

        assert!(whitelist.is_whitelisted("192.168.1.100"));
        assert!(whitelist.is_whitelisted("10.0.0.1"));
        assert!(!whitelist.is_whitelisted("192.168.1.101"));
        assert_eq!(whitelist.ip_count(), 2);
        assert_eq!(whitelist.cidr_count(), 0);
    }

    #[test]
    fn test_cidr_whitelist() {
        let entries = vec![
            "cidr:192.168.0.0/24".to_string(),
            "cidr:10.0.0.0/8".to_string(),
        ];
        let whitelist = GlobalWhitelist::from_entries(entries);

        assert!(whitelist.is_whitelisted("192.168.0.1"));
        assert!(whitelist.is_whitelisted("192.168.0.254"));
        assert!(!whitelist.is_whitelisted("192.168.1.1")); // Different /24
        assert!(whitelist.is_whitelisted("10.1.2.3"));
        assert!(!whitelist.is_whitelisted("11.0.0.1"));
        assert_eq!(whitelist.ip_count(), 0);
        assert_eq!(whitelist.cidr_count(), 2);
    }

    #[test]
    fn test_mixed_whitelist() {
        let entries = vec![
            "ip:1.2.3.4".to_string(),
            "cidr:192.168.0.0/16".to_string(),
        ];
        let whitelist = GlobalWhitelist::from_entries(entries);

        // Exact IP match
        assert!(whitelist.is_whitelisted("1.2.3.4"));
        assert!(!whitelist.is_whitelisted("1.2.3.5"));

        // CIDR match
        assert!(whitelist.is_whitelisted("192.168.0.1"));
        assert!(whitelist.is_whitelisted("192.168.255.255"));
        assert!(!whitelist.is_whitelisted("192.169.0.1"));
    }

    #[test]
    fn test_ipv6_whitelist() {
        let entries = vec![
            "ip:::1".to_string(),
            "ip:2001:db8::1".to_string(),
            "cidr:2001:db8::/32".to_string(),
        ];
        let whitelist = GlobalWhitelist::from_entries(entries);

        assert!(whitelist.is_whitelisted("::1"));
        assert!(whitelist.is_whitelisted("2001:db8::1"));
        assert!(whitelist.is_whitelisted("2001:db8:1234::1")); // In CIDR
        assert!(!whitelist.is_whitelisted("2001:db9::1")); // Different prefix
    }

    #[test]
    fn test_invalid_entries() {
        let entries = vec![
            "ip:not-an-ip".to_string(),
            "cidr:invalid".to_string(),
            "unknown:format".to_string(),
            "ip:192.168.1.1".to_string(), // Valid one
        ];
        let whitelist = GlobalWhitelist::from_entries(entries);

        // Only the valid entry should be loaded
        assert_eq!(whitelist.ip_count(), 1);
        assert_eq!(whitelist.cidr_count(), 0);
        assert!(whitelist.is_whitelisted("192.168.1.1"));
    }

    #[test]
    fn test_invalid_ip_input() {
        let entries = vec!["ip:192.168.1.1".to_string()];
        let whitelist = GlobalWhitelist::from_entries(entries);

        // Invalid input should return false, not panic
        assert!(!whitelist.is_whitelisted("not-an-ip"));
        assert!(!whitelist.is_whitelisted(""));
    }
}
