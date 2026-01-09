//! ACME/Let's Encrypt client for automatic certificate management

// AcmeClient superseded by AcmeClientWithSharedChallenges in renewal.rs
#![allow(dead_code)]

use dashmap::DashMap;
use instant_acme::{
    Account, AccountCredentials, AuthorizationStatus, ChallengeType,
    Identifier, NewAccount, NewOrder, OrderStatus,
};
use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, PKCS_ECDSA_P256_SHA256};
use std::sync::Arc;
use std::time::Duration;
use tokio::time::sleep;
use tracing::{debug, info};

use fred::prelude::*;

use super::config::DomainTlsConfig;
use super::cert_store::CertStore;

/// ACME directory URLs
pub const ACME_PRODUCTION_URL: &str = "https://acme-v02.api.letsencrypt.org/directory";
pub const ACME_STAGING_URL: &str = "https://acme-staging-v02.api.letsencrypt.org/directory";

/// Active ACME challenges for HTTP-01 validation
/// Maps: token -> authorization (the response to return)
#[derive(Default)]
pub struct AcmeChallenges {
    challenges: DashMap<String, String>,
}

impl AcmeChallenges {
    pub fn new() -> Self {
        AcmeChallenges {
            challenges: DashMap::new(),
        }
    }

    /// Add a challenge
    pub fn add(&self, token: &str, authorization: &str) {
        self.challenges.insert(token.to_string(), authorization.to_string());
    }

    /// Get a challenge response
    pub fn get(&self, token: &str) -> Option<String> {
        self.challenges.get(token).map(|r| r.clone())
    }

    /// Remove a challenge
    pub fn remove(&self, token: &str) {
        self.challenges.remove(token);
    }
}

/// ACME challenge for HTTP-01 validation
pub struct AcmeChallenge {
    pub domain: String,
    pub token: String,
    pub authorization: String,
}

/// ACME client for certificate management
pub struct AcmeClient {
    /// Active challenges
    challenges: Arc<AcmeChallenges>,
}

impl AcmeClient {
    pub fn new() -> Self {
        AcmeClient {
            challenges: Arc::new(AcmeChallenges::new()),
        }
    }

    /// Get the challenges store (for HTTP-01 challenge server)
    pub fn challenges(&self) -> Arc<AcmeChallenges> {
        self.challenges.clone()
    }

    /// Request a certificate for a domain via ACME HTTP-01
    ///
    /// Steps:
    /// 1. Create or load ACME account
    /// 2. Create order for domain
    /// 3. Serve HTTP-01 challenge on /.well-known/acme-challenge/{token}
    /// 4. Wait for validation
    /// 5. Download certificate
    /// 6. Store in Redis
    pub async fn request_certificate(
        &self,
        redis: &RedisClient,
        cert_store: &CertStore,
        domain: &str,
        email: &str,
        staging: bool,
    ) -> Result<(), String> {
        info!(
            "Requesting {} certificate for {} (email: {})",
            if staging { "staging" } else { "production" },
            domain,
            email
        );

        // Update status to pending
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_status(domain),
                "pending",
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set status: {}", e))?;

        // Select directory
        let directory_url = if staging {
            ACME_STAGING_URL
        } else {
            ACME_PRODUCTION_URL
        };

        // Create ACME account
        let account = self.get_or_create_account(redis, email, directory_url).await?;

        // Create order
        let identifiers = vec![Identifier::Dns(domain.to_string())];
        let mut order = account
            .new_order(&NewOrder { identifiers: &identifiers })
            .await
            .map_err(|e| format!("Failed to create order: {}", e))?;

        // Process authorizations
        let authorizations = order
            .authorizations()
            .await
            .map_err(|e| format!("Failed to get authorizations: {}", e))?;

        for auth in authorizations {
            // Find HTTP-01 challenge
            let challenge = auth
                .challenges
                .iter()
                .find(|c| c.r#type == ChallengeType::Http01)
                .ok_or("No HTTP-01 challenge available")?;

            // Get challenge token and authorization
            let token = &challenge.token;
            let key_authorization = order.key_authorization(challenge);
            let key_auth_str = key_authorization.as_str().to_string();

            info!("HTTP-01 challenge for {}: token={}", domain, token);

            // Register challenge for HTTP server
            self.challenges.add(token, &key_auth_str);

            // Set challenge as ready
            order
                .set_challenge_ready(&challenge.url)
                .await
                .map_err(|e| format!("Failed to set challenge ready: {}", e))?;

            // Wait for challenge validation (with timeout)
            let mut attempts = 0;
            let max_attempts = 30;
            loop {
                sleep(Duration::from_secs(2)).await;
                attempts += 1;

                let auth_status = order
                    .authorizations()
                    .await
                    .map_err(|e| format!("Failed to check authorization: {}", e))?;

                let current_auth = auth_status
                    .iter()
                    .find(|a| a.identifier == auth.identifier)
                    .ok_or("Authorization not found")?;

                match current_auth.status {
                    AuthorizationStatus::Valid => {
                        info!("Challenge validated for {}", domain);
                        break;
                    }
                    AuthorizationStatus::Invalid => {
                        self.challenges.remove(token);
                        return Err(format!(
                            "Challenge failed for {}. Make sure the domain points to this server and port 80 is accessible.",
                            domain
                        ));
                    }
                    AuthorizationStatus::Pending => {
                        if attempts >= max_attempts {
                            self.challenges.remove(token);
                            return Err("Challenge validation timed out".to_string());
                        }
                        debug!(
                            "Waiting for challenge validation... ({}/{})",
                            attempts, max_attempts
                        );
                    }
                    _ => {}
                }
            }

            // Remove challenge after validation
            self.challenges.remove(token);
        }

        // Generate CSR
        let key_pair = KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256)
            .map_err(|e| format!("Failed to generate key pair: {}", e))?;

        let mut params = CertificateParams::default();
        let mut dn = DistinguishedName::new();
        dn.push(DnType::CommonName, domain);
        params.distinguished_name = dn;
        let san_domain = domain.try_into()
            .map_err(|e| format!("Invalid domain name '{}': {:?}", domain, e))?;
        params.subject_alt_names = vec![rcgen::SanType::DnsName(san_domain)];

        let csr = params
            .serialize_request(&key_pair)
            .map_err(|e| format!("Failed to generate CSR: {}", e))?;

        // Finalize order with CSR
        order
            .finalize(csr.der())
            .await
            .map_err(|e| format!("Failed to finalize order: {}", e))?;

        // Wait for order to be ready
        let mut attempts = 0;
        let max_attempts = 30;
        let cert_chain = loop {
            sleep(Duration::from_secs(2)).await;
            attempts += 1;

            // Refresh order state from ACME server
            order.refresh()
                .await
                .map_err(|e| format!("Failed to refresh order: {}", e))?;

            let status = order.state();

            match status.status {
                OrderStatus::Valid => {
                    let cert = order
                        .certificate()
                        .await
                        .map_err(|e| format!("Failed to download certificate: {}", e))?
                        .ok_or("No certificate returned")?;
                    break cert;
                }
                OrderStatus::Invalid => {
                    return Err("Order became invalid".to_string());
                }
                _ => {
                    if attempts >= max_attempts {
                        return Err("Timed out waiting for certificate".to_string());
                    }
                    debug!("Waiting for certificate... ({}/{})", attempts, max_attempts);
                }
            }
        };

        // Parse certificate chain
        let cert_pem = cert_chain;
        let key_pem = key_pair.serialize_pem();

        // Store in Redis
        self.store_certificate(redis, domain, &cert_pem, &key_pem, staging)
            .await?;

        // Update cert store
        cert_store.update(domain, &cert_pem, &key_pem, None)?;

        info!("Certificate issued and stored for {}", domain);
        Ok(())
    }

    /// Get or create ACME account
    async fn get_or_create_account(
        &self,
        redis: &RedisClient,
        email: &str,
        directory_url: &str,
    ) -> Result<Account, String> {
        let account_key = format!("fh:acme:account:{}", email);

        // Try to load existing account
        let existing: Option<String> = redis
            .get(&account_key)
            .await
            .ok()
            .flatten();

        if let Some(creds_json) = existing {
            if let Ok(creds) = serde_json::from_str::<AccountCredentials>(&creds_json) {
                if let Ok(account) = Account::from_credentials(creds).await {
                    debug!("Loaded existing ACME account for {}", email);
                    return Ok(account);
                }
            }
        }

        // Create new account
        info!("Creating new ACME account for {}", email);
        let (account, creds) = Account::create(
            &NewAccount {
                contact: &[&format!("mailto:{}", email)],
                terms_of_service_agreed: true,
                only_return_existing: false,
            },
            directory_url,
            None,
        )
        .await
        .map_err(|e| format!("Failed to create ACME account: {}", e))?;

        // Store credentials
        let creds_json = serde_json::to_string(&creds)
            .map_err(|e| format!("Failed to serialize credentials: {}", e))?;
        redis
            .set::<(), _, _>(&account_key, &creds_json, None, None, false)
            .await
            .map_err(|e| format!("Failed to store account: {}", e))?;

        Ok(account)
    }

    /// Store certificate in Redis
    async fn store_certificate(
        &self,
        redis: &RedisClient,
        domain: &str,
        cert_pem: &str,
        key_pem: &str,
        staging: bool,
    ) -> Result<(), String> {
        // Store certificate
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_cert(domain),
                cert_pem,
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to store cert: {}", e))?;

        // Store key
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_key(domain),
                key_pem,
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to store key: {}", e))?;

        // Update mode
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_mode(domain),
                "acme",
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set mode: {}", e))?;

        // Update status
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_status(domain),
                "active",
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set status: {}", e))?;

        // Store ACME staging flag
        redis
            .set::<(), _, _>(
                DomainTlsConfig::redis_key_acme_staging(domain),
                if staging { "true" } else { "false" },
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set staging flag: {}", e))?;

        // Set expiry (90 days for Let's Encrypt, but we renew at 60)
        let expires_at = chrono::Utc::now().timestamp() + (90 * 24 * 60 * 60);
        redis
            .set::<(), _, _>(
                format!("fh:domain:{}:tls:expires_at", domain),
                expires_at.to_string(),
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set expiry: {}", e))?;

        // Set issuer
        let issuer = if staging {
            "Let's Encrypt (Staging)"
        } else {
            "Let's Encrypt"
        };
        redis
            .set::<(), _, _>(
                format!("fh:domain:{}:tls:issuer", domain),
                issuer,
                None,
                None,
                false,
            )
            .await
            .map_err(|e| format!("Failed to set issuer: {}", e))?;

        Ok(())
    }
}

impl Default for AcmeClient {
    fn default() -> Self {
        Self::new()
    }
}
