//! TLS configuration types

// Configuration types for future TLS management features
#![allow(dead_code)]

use serde::{Deserialize, Serialize};

/// TLS mode for a domain
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TlsMode {
    /// TLS disabled (HTTP only) - not recommended
    Off,
    /// Let's Encrypt certificate
    Acme,
    /// Custom PEM certificate uploaded by user
    Custom,
}

impl Default for TlsMode {
    fn default() -> Self {
        TlsMode::Off
    }
}

impl TlsMode {
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "acme" => TlsMode::Acme,
            "custom" => TlsMode::Custom,
            _ => TlsMode::Off,
        }
    }
}

/// Per-domain TLS configuration
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DomainTlsConfig {
    pub domain: String,
    pub mode: TlsMode,
    pub acme: Option<AcmeConfig>,
    pub status: TlsStatus,
    pub expires_at: Option<i64>,
    pub issued_at: Option<i64>,
    pub issuer: Option<String>,
    pub error: Option<String>,
}

/// ACME-specific configuration
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AcmeConfig {
    /// Contact email for Let's Encrypt notifications
    pub email: String,
    /// Use staging server (for testing)
    pub staging: bool,
}

impl Default for AcmeConfig {
    fn default() -> Self {
        AcmeConfig {
            email: String::new(),
            staging: true, // Default to staging for safety
        }
    }
}

/// TLS certificate status
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TlsStatus {
    /// No certificate configured
    Unconfigured,
    /// Certificate request pending
    Pending,
    /// Certificate active and valid
    Active,
    /// Certificate expired
    Expired,
    /// Certificate request failed
    Error,
}

impl Default for TlsStatus {
    fn default() -> Self {
        TlsStatus::Unconfigured
    }
}

impl TlsStatus {
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "pending" => TlsStatus::Pending,
            "active" => TlsStatus::Active,
            "expired" => TlsStatus::Expired,
            "error" => TlsStatus::Error,
            _ => TlsStatus::Unconfigured,
        }
    }
}

/// Global TLS server configuration
#[derive(Debug, Clone)]
pub struct TlsConfig {
    /// HTTP address for ACME challenges and redirect
    pub http_address: String,
    /// HTTPS address for TLS termination
    pub https_address: String,
    /// Path to store certificates (optional, primarily uses Redis)
    pub cert_path: Option<String>,
}

impl Default for TlsConfig {
    fn default() -> Self {
        TlsConfig {
            http_address: "0.0.0.0:80".to_string(),
            https_address: "0.0.0.0:443".to_string(),
            cert_path: Some("/certs".to_string()),
        }
    }
}

/// Redis key helpers for TLS configuration
impl DomainTlsConfig {
    /// Redis key prefix for domain TLS config
    pub fn redis_key_prefix(domain: &str) -> String {
        format!("fh:domain:{}:tls", domain)
    }

    /// Redis key for TLS mode
    pub fn redis_key_mode(domain: &str) -> String {
        format!("fh:domain:{}:tls:mode", domain)
    }

    /// Redis key for certificate PEM
    pub fn redis_key_cert(domain: &str) -> String {
        format!("fh:domain:{}:tls:cert", domain)
    }

    /// Redis key for private key PEM
    pub fn redis_key_key(domain: &str) -> String {
        format!("fh:domain:{}:tls:key", domain)
    }

    /// Redis key for certificate chain
    pub fn redis_key_chain(domain: &str) -> String {
        format!("fh:domain:{}:tls:chain", domain)
    }

    /// Redis key for status
    pub fn redis_key_status(domain: &str) -> String {
        format!("fh:domain:{}:tls:status", domain)
    }

    /// Redis key for ACME email
    pub fn redis_key_acme_email(domain: &str) -> String {
        format!("fh:domain:{}:tls:acme:email", domain)
    }

    /// Redis key for ACME staging flag
    pub fn redis_key_acme_staging(domain: &str) -> String {
        format!("fh:domain:{}:tls:acme:staging", domain)
    }

    /// Redis key for error message
    pub fn redis_key_error(domain: &str) -> String {
        format!("fh:domain:{}:tls:error", domain)
    }
}
