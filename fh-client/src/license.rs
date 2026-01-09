//! License status tracking for header injection
//!
//! When a license is expired (beyond grace period), exceeded, or unlicensed,
//! fh-client injects an X-Yaimbo-License header into responses to notify
//! site owners of the license issue.

// Header injection methods for future license enforcement
#![allow(dead_code)]

use arc_swap::ArcSwap;
use fred::prelude::*;
use std::sync::Arc;
use tracing::{info, warn};

/// License status values (mirrors fh-admin/server/services/license_service.dart)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LicenseStatus {
    /// Valid license active
    Active,
    /// License expired but within 14-day grace period
    Expired,
    /// License expired and grace period ended
    ExpiredNoGrace,
    /// Domain quota exceeded
    Exceeded,
    /// No license (free tier: 1 tenant, 1 domain)
    Unlicensed,
    /// License released from this instance
    Released,
}

impl LicenseStatus {
    /// Parse status from Redis string value
    pub fn from_str(s: &str) -> Self {
        match s {
            "active" => Self::Active,
            "expired" => Self::Expired,
            "expiredNoGrace" => Self::ExpiredNoGrace,
            "exceeded" => Self::Exceeded,
            "unlicensed" => Self::Unlicensed,
            "released" => Self::Released,
            _ => {
                warn!("Unknown license status '{}', defaulting to Unlicensed", s);
                Self::Unlicensed
            }
        }
    }

    /// Check if this status requires header injection
    pub fn requires_header(&self) -> bool {
        matches!(
            self,
            Self::ExpiredNoGrace | Self::Exceeded | Self::Unlicensed | Self::Released
        )
    }

    /// Get the header value for injection
    pub fn header_value(&self) -> Option<&'static str> {
        match self {
            Self::ExpiredNoGrace => Some("expired"),
            Self::Exceeded => Some("exceeded"),
            Self::Unlicensed => Some("unlicensed"),
            Self::Released => Some("released"),
            _ => None,
        }
    }
}

/// Thread-safe license status holder with atomic updates
pub struct LicenseStatusHolder {
    status: ArcSwap<LicenseStatus>,
}

impl LicenseStatusHolder {
    /// Create a new holder with default Unlicensed status (free tier)
    pub fn new() -> Self {
        Self {
            status: ArcSwap::from_pointee(LicenseStatus::Unlicensed),
        }
    }

    /// Get the current license status
    pub fn get(&self) -> LicenseStatus {
        **self.status.load()
    }

    /// Update the license status
    pub fn set(&self, status: LicenseStatus) {
        self.status.store(Arc::new(status));
    }

    /// Load license status from Redis
    pub async fn load_from_redis(
        &self,
        client: &RedisClient,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let status_str: Option<String> = client.get("fh:license:status").await?;

        let status = match status_str {
            Some(s) => {
                let parsed = LicenseStatus::from_str(&s);
                info!("Loaded license status from Redis: {:?}", parsed);
                parsed
            }
            None => {
                // No status set - assume unlicensed (free tier)
                info!("No license status in Redis, defaulting to Unlicensed (free tier)");
                LicenseStatus::Unlicensed
            }
        };

        self.set(status);
        Ok(())
    }

    /// Check if headers should be injected for the current status
    pub fn should_inject_header(&self) -> bool {
        self.get().requires_header()
    }

    /// Get the header value to inject (if any)
    pub fn get_header_value(&self) -> Option<&'static str> {
        self.get().header_value()
    }
}

impl Default for LicenseStatusHolder {
    fn default() -> Self {
        Self::new()
    }
}
