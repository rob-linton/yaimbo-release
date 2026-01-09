//! SNI (Server Name Indication) certificate resolver
//!
//! Implements rustls ResolvesServerCert to select the appropriate certificate
//! based on the hostname provided in the TLS ClientHello.

// cert_store method for future certificate management
#![allow(dead_code)]

use rustls::server::{ClientHello, ResolvesServerCert};
use rustls::sign::CertifiedKey;
use std::sync::Arc;
use tracing::debug;

use super::cert_store::CertStore;

/// SNI-based certificate resolver
///
/// When a TLS client connects, it sends the desired hostname in the ClientHello
/// message (SNI extension). This resolver looks up the appropriate certificate
/// for that hostname.
///
/// Resolution order:
/// 1. Exact domain match (e.g., "api.example.com")
/// 2. Wildcard match (e.g., "*.example.com")
/// 3. Fallback (self-signed certificate)
pub struct SniResolver {
    cert_store: Arc<CertStore>,
}

impl SniResolver {
    /// Create a new SNI resolver backed by the given certificate store
    pub fn new(cert_store: Arc<CertStore>) -> Self {
        SniResolver { cert_store }
    }

    /// Get the underlying certificate store
    pub fn cert_store(&self) -> &Arc<CertStore> {
        &self.cert_store
    }
}

impl ResolvesServerCert for SniResolver {
    /// Resolve the certificate for the given ClientHello
    ///
    /// This is called by rustls during the TLS handshake, BEFORE encryption
    /// is established. The client has sent us the hostname it wants (SNI),
    /// and we need to return the appropriate certificate.
    fn resolve(&self, client_hello: ClientHello<'_>) -> Option<Arc<CertifiedKey>> {
        // Get SNI hostname from ClientHello
        let sni_hostname = match client_hello.server_name() {
            Some(name) => name,
            None => {
                // No SNI provided - use fallback
                debug!("No SNI in ClientHello, using fallback certificate");
                return Some(self.cert_store.fallback());
            }
        };

        debug!("SNI resolver: looking up certificate for {}", sni_hostname);

        // Look up certificate (handles exact match, wildcard, and fallback)
        Some(self.cert_store.get(sni_hostname))
    }
}

impl std::fmt::Debug for SniResolver {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SniResolver")
            .field("domains", &self.cert_store.domains())
            .finish()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_sni_resolver_creation() {
        let store = Arc::new(CertStore::new().unwrap());
        let resolver = SniResolver::new(store);
        // Just verify it can be created
        let _ = format!("{:?}", resolver);
    }
}
