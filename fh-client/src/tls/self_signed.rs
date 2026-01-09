//! Self-signed certificate generation for initial bootstrap

// DER conversion methods for future rustls integration
#![allow(dead_code)]

use rcgen::{
    CertificateParams, DistinguishedName, DnType, KeyPair, SanType,
    PKCS_ECDSA_P256_SHA256,
};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use std::time::Duration;

/// Generated self-signed certificate and key
pub struct SelfSignedCert {
    /// DER-encoded certificate
    pub cert_der: Vec<u8>,
    /// DER-encoded private key
    pub key_der: Vec<u8>,
    /// PEM-encoded certificate (for display/storage)
    pub cert_pem: String,
    /// PEM-encoded private key (for storage)
    pub key_pem: String,
}

/// Generate a self-signed certificate for initial bootstrap
///
/// Creates a certificate valid for:
/// - localhost
/// - 127.0.0.1
/// - Any provided additional domains/IPs
///
/// The certificate is valid for 365 days and uses ECDSA P-256.
pub fn generate_self_signed(
    common_name: &str,
    additional_sans: &[String],
) -> Result<SelfSignedCert, String> {
    // Generate ECDSA P-256 key pair
    let key_pair = KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256)
        .map_err(|e| format!("Failed to generate key pair: {}", e))?;

    // Build certificate parameters
    let mut params = CertificateParams::default();

    // Distinguished name
    let mut dn = DistinguishedName::new();
    dn.push(DnType::CommonName, common_name);
    dn.push(DnType::OrganizationName, "FrontHouse Self-Signed");
    params.distinguished_name = dn;

    // Subject alternative names
    let mut sans = vec![
        SanType::DnsName("localhost".try_into().unwrap()),
        SanType::IpAddress(std::net::IpAddr::V4(std::net::Ipv4Addr::new(127, 0, 0, 1))),
        SanType::IpAddress(std::net::IpAddr::V6(std::net::Ipv6Addr::LOCALHOST)),
    ];

    // Add additional SANs
    for san in additional_sans {
        if let Ok(ip) = san.parse::<std::net::IpAddr>() {
            sans.push(SanType::IpAddress(ip));
        } else if let Ok(dns) = san.clone().try_into() {
            sans.push(SanType::DnsName(dns));
        }
    }
    params.subject_alt_names = sans;

    // Validity: 365 days
    params.not_before = time::OffsetDateTime::now_utc();
    params.not_after = params.not_before + Duration::from_secs(365 * 24 * 60 * 60);

    // Self-signed (no CA)
    params.is_ca = rcgen::IsCa::NoCa;

    // Generate certificate
    let cert = params
        .self_signed(&key_pair)
        .map_err(|e| format!("Failed to generate certificate: {}", e))?;

    // Get DER and PEM formats
    let cert_der = cert.der().to_vec();
    let key_der = key_pair.serialize_der();
    let cert_pem = cert.pem();
    let key_pem = key_pair.serialize_pem();

    Ok(SelfSignedCert {
        cert_der,
        key_der,
        cert_pem,
        key_pem,
    })
}

/// Convert self-signed cert to rustls types
impl SelfSignedCert {
    pub fn to_rustls_cert(&self) -> CertificateDer<'static> {
        CertificateDer::from(self.cert_der.clone())
    }

    pub fn to_rustls_key(&self) -> PrivateKeyDer<'static> {
        PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(self.key_der.clone()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_generate_self_signed() {
        let cert = generate_self_signed("test.local", &[]).unwrap();
        assert!(!cert.cert_pem.is_empty());
        assert!(!cert.key_pem.is_empty());
        assert!(cert.cert_pem.contains("BEGIN CERTIFICATE"));
        assert!(cert.key_pem.contains("BEGIN PRIVATE KEY"));
    }

    #[test]
    fn test_generate_with_additional_sans() {
        let cert = generate_self_signed(
            "example.com",
            &["192.168.1.1".to_string(), "api.example.com".to_string()],
        )
        .unwrap();
        assert!(!cert.cert_pem.is_empty());
    }
}
