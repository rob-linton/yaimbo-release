//! TLS module for fh-client
//!
//! Provides native TLS termination with:
//! - SNI-based certificate selection for multi-domain support
//! - Self-signed certificate generation for initial bootstrap
//! - ACME/Let's Encrypt certificate automation
//! - Hot-reload via Redis pub/sub
//!
//! Architecture:
//! - Certificates stored in Redis per-domain
//! - SniResolver implements rustls ResolvesServerCert
//! - ArcSwap enables hot-reload without dropping connections

mod config;
mod cert_store;
mod sni_resolver;
mod self_signed;
mod acme;
mod server;
mod renewal;

pub use config::DomainTlsConfig;
pub use cert_store::CertStore;
pub use acme::AcmeChallenges;
pub use server::start_tls_server;
pub use renewal::{start_renewal_task, request_certificate_now};
