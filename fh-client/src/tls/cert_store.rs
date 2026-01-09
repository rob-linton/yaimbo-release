//! Certificate storage with hot-reload support

// has_cert method for future certificate management features
#![allow(dead_code)]

use arc_swap::ArcSwap;
use dashmap::DashMap;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use rustls::sign::CertifiedKey;
use rustls_pemfile::{certs, pkcs8_private_keys};
use std::io::BufReader;
use std::sync::Arc;
use tracing::{debug, info, warn};

use fred::prelude::*;
use fred::types::Scanner;
use futures_util::StreamExt;

use super::config::DomainTlsConfig;
use super::self_signed::generate_self_signed;

/// Certificate store with hot-reload support
pub struct CertStore {
    /// Domain -> CertifiedKey mapping
    certs: Arc<DashMap<String, Arc<CertifiedKey>>>,
    /// Fallback certificate (self-signed)
    fallback: Arc<ArcSwap<CertifiedKey>>,
}

impl CertStore {
    /// Create a new certificate store with a self-signed fallback
    pub fn new() -> Result<Self, String> {
        // Generate self-signed fallback certificate
        let self_signed = generate_self_signed("FrontHouse", &[])?;
        let fallback_key = create_certified_key(
            &self_signed.cert_pem,
            &self_signed.key_pem,
            None,
        )?;

        info!("Generated self-signed fallback certificate");

        Ok(CertStore {
            certs: Arc::new(DashMap::new()),
            fallback: Arc::new(ArcSwap::new(Arc::new(fallback_key))),
        })
    }

    /// Get certificate for a domain (or fallback if not found)
    pub fn get(&self, domain: &str) -> Arc<CertifiedKey> {
        // Exact match
        if let Some(cert) = self.certs.get(domain) {
            return cert.clone();
        }

        // Try wildcard match (e.g., *.example.com)
        if let Some(dot_pos) = domain.find('.') {
            let wildcard = format!("*{}", &domain[dot_pos..]);
            if let Some(cert) = self.certs.get(&wildcard) {
                return cert.clone();
            }
        }

        // Fallback to self-signed
        debug!("No certificate for {}, using fallback", domain);
        self.fallback.load_full()
    }

    /// Check if a certificate exists for a domain
    pub fn has_cert(&self, domain: &str) -> bool {
        self.certs.contains_key(domain)
    }

    /// Update or add a certificate
    pub fn update(&self, domain: &str, cert_pem: &str, key_pem: &str, chain_pem: Option<&str>) -> Result<(), String> {
        let key = create_certified_key(cert_pem, key_pem, chain_pem)?;
        self.certs.insert(domain.to_string(), Arc::new(key));
        info!("Updated certificate for {}", domain);
        Ok(())
    }

    /// Remove a certificate
    pub fn remove(&self, domain: &str) {
        self.certs.remove(domain);
        info!("Removed certificate for {}", domain);
    }

    /// Load all certificates from Redis
    pub async fn load_from_redis(&self, redis: &RedisClient) -> Result<usize, String> {
        // Scan for all domain TLS cert keys
        let pattern = "fh:domain:*:tls:cert";
        let mut loaded = 0;

        // Use SCAN to find all certificate keys (same pattern as routes.rs)
        let mut scanner = redis.scan(pattern, Some(1000), None);

        while let Some(result) = scanner.next().await {
            let mut scan_result = result.map_err(|e| format!("Redis SCAN failed: {}", e))?;
            let keys = scan_result.take_results().unwrap_or_default();

            for redis_key in keys {
                let key: String = redis_key.into_string().unwrap_or_default();
                if key.is_empty() {
                    continue;
                }

                // Extract domain from key: fh:domain:{domain}:tls:cert
                let parts: Vec<&str> = key.split(':').collect();
                if parts.len() >= 3 {
                    let domain = parts[2];
                    if let Err(e) = self.load_domain_cert(redis, domain).await {
                        warn!("Failed to load certificate for {}: {}", domain, e);
                    } else {
                        loaded += 1;
                    }
                }
            }
        }

        info!("Loaded {} certificates from Redis", loaded);
        Ok(loaded)
    }

    /// Load a single domain's certificate from Redis
    pub async fn load_domain_cert(&self, redis: &RedisClient, domain: &str) -> Result<(), String> {
        // Check mode first
        let mode: Option<String> = redis
            .get(DomainTlsConfig::redis_key_mode(domain))
            .await
            .map_err(|e| format!("Failed to get TLS mode: {}", e))?;

        match mode.as_deref() {
            Some("acme") | Some("custom") => {
                // Load certificate
                let cert_pem: Option<String> = redis
                    .get(DomainTlsConfig::redis_key_cert(domain))
                    .await
                    .map_err(|e| format!("Failed to get cert: {}", e))?;

                let key_pem: Option<String> = redis
                    .get(DomainTlsConfig::redis_key_key(domain))
                    .await
                    .map_err(|e| format!("Failed to get key: {}", e))?;

                let chain_pem: Option<String> = redis
                    .get(DomainTlsConfig::redis_key_chain(domain))
                    .await
                    .ok()
                    .flatten();

                match (cert_pem, key_pem) {
                    (Some(cert), Some(key)) => {
                        self.update(domain, &cert, &key, chain_pem.as_deref())?;
                        debug!("Loaded certificate for {}", domain);
                        Ok(())
                    }
                    _ => Err(format!("Missing certificate or key for {}", domain)),
                }
            }
            _ => {
                // TLS off or not configured
                debug!("TLS not configured for {}", domain);
                Ok(())
            }
        }
    }

    /// Get the fallback certificate
    pub fn fallback(&self) -> Arc<CertifiedKey> {
        self.fallback.load_full()
    }

    /// Get all loaded domains
    pub fn domains(&self) -> Vec<String> {
        self.certs.iter().map(|r| r.key().clone()).collect()
    }
}

/// Create a CertifiedKey from PEM strings
fn create_certified_key(
    cert_pem: &str,
    key_pem: &str,
    chain_pem: Option<&str>,
) -> Result<CertifiedKey, String> {
    // Parse certificate
    let mut cert_reader = BufReader::new(cert_pem.as_bytes());
    let cert_chain: Vec<CertificateDer<'static>> = certs(&mut cert_reader)
        .filter_map(|r| r.ok())
        .collect();

    if cert_chain.is_empty() {
        return Err("No certificates found in PEM".to_string());
    }

    // Add chain certificates if provided
    let mut full_chain = cert_chain;
    if let Some(chain) = chain_pem {
        let mut chain_reader = BufReader::new(chain.as_bytes());
        let chain_certs: Vec<CertificateDer<'static>> = certs(&mut chain_reader)
            .filter_map(|r| r.ok())
            .collect();
        full_chain.extend(chain_certs);
    }

    // Parse private key
    let mut key_reader = BufReader::new(key_pem.as_bytes());
    let keys: Vec<PrivatePkcs8KeyDer<'static>> = pkcs8_private_keys(&mut key_reader)
        .filter_map(|r| r.ok())
        .collect();

    if keys.is_empty() {
        return Err("No private keys found in PEM".to_string());
    }

    // SAFETY: We just verified keys is not empty above
    let private_key = PrivateKeyDer::Pkcs8(keys.into_iter().next().expect("non-empty check above"));

    // Create signing key
    let signing_key = rustls::crypto::ring::sign::any_supported_type(&private_key)
        .map_err(|e| format!("Invalid private key: {:?}", e))?;

    Ok(CertifiedKey::new(full_chain, signing_key))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_cert_store_new() {
        let store = CertStore::new().unwrap();
        assert!(store.certs.is_empty());
        // Fallback should exist
        let _fallback = store.fallback();
    }

    #[test]
    fn test_cert_store_get_fallback() {
        let store = CertStore::new().unwrap();
        // Unknown domain should return fallback
        let cert = store.get("unknown.example.com");
        // Just verify we got something (fallback)
        let _ = cert;
    }
}
