//! Certificate renewal background task
//!
//! Periodically checks for expiring ACME certificates and renews them.
//! Let's Encrypt certificates are valid for 90 days; we renew at 30 days remaining.

use std::sync::Arc;
use std::time::Duration;
use tokio::time::{interval, MissedTickBehavior};
use tracing::{debug, error, info, warn};

use fred::prelude::*;
use fred::types::Scanner;
use futures_util::StreamExt;

use super::cert_store::CertStore;
use super::config::DomainTlsConfig;

/// Days before expiry to trigger renewal (Let's Encrypt recommends 30)
const RENEWAL_THRESHOLD_DAYS: i64 = 30;

/// Check interval (24 hours)
const CHECK_INTERVAL_HOURS: u64 = 24;

/// Start the certificate renewal background task
pub async fn start_renewal_task(
    redis: RedisClient,
    cert_store: Arc<CertStore>,
    acme_challenges: Arc<super::AcmeChallenges>,
) {
    info!("Starting certificate renewal background task (checking every {} hours)", CHECK_INTERVAL_HOURS);

    let mut check_interval = interval(Duration::from_secs(CHECK_INTERVAL_HOURS * 60 * 60));
    check_interval.set_missed_tick_behavior(MissedTickBehavior::Skip);

    // Run initial check after a short delay (don't block startup)
    tokio::spawn(async move {
        // Wait 5 minutes before first check to let system stabilize
        tokio::time::sleep(Duration::from_secs(300)).await;

        loop {
            check_interval.tick().await;

            info!("Running certificate renewal check...");
            match check_and_renew_certificates(&redis, &cert_store, &acme_challenges).await {
                Ok(renewed) => {
                    if renewed > 0 {
                        info!("Renewed {} certificate(s)", renewed);
                    } else {
                        debug!("No certificates needed renewal");
                    }
                }
                Err(e) => {
                    error!("Certificate renewal check failed: {}", e);
                }
            }
        }
    });
}

/// Check all ACME certificates and renew those expiring soon
async fn check_and_renew_certificates(
    redis: &RedisClient,
    cert_store: &CertStore,
    acme_challenges: &Arc<super::AcmeChallenges>,
) -> Result<usize, String> {
    let mut renewed = 0;
    let now = chrono::Utc::now().timestamp();
    let renewal_threshold = now + (RENEWAL_THRESHOLD_DAYS * 24 * 60 * 60);

    // Scan for all domain TLS mode keys
    let pattern = "fh:domain:*:tls:mode";
    let mut scanner = redis.scan(pattern, Some(1000), None);

    while let Some(result) = scanner.next().await {
        let mut scan_result = result.map_err(|e| format!("Redis SCAN failed: {}", e))?;
        let keys = scan_result.take_results().unwrap_or_default();

        for redis_key in keys {
            let key: String = redis_key.into_string().unwrap_or_default();
            if key.is_empty() {
                continue;
            }

            // Extract domain from key: fh:domain:{domain}:tls:mode
            let parts: Vec<&str> = key.split(':').collect();
            if parts.len() < 3 {
                continue;
            }
            let domain = parts[2];

            // Check if ACME mode
            let mode: Option<String> = redis.get(&key).await.ok().flatten();
            if mode.as_deref() != Some("acme") {
                continue;
            }

            // Check expiry
            let expires_key = format!("fh:domain:{}:tls:expires_at", domain);
            let expires_at: Option<String> = redis.get(&expires_key).await.ok().flatten();

            let expires_ts = expires_at
                .and_then(|s| s.parse::<i64>().ok())
                .unwrap_or(0);

            if expires_ts == 0 {
                warn!("No expiry timestamp for ACME domain {}, triggering renewal", domain);
            } else if expires_ts > renewal_threshold {
                let days_left = (expires_ts - now) / (24 * 60 * 60);
                debug!("Certificate for {} expires in {} days, no renewal needed", domain, days_left);
                continue;
            } else {
                let days_left = (expires_ts - now) / (24 * 60 * 60);
                info!("Certificate for {} expires in {} days, triggering renewal", domain, days_left);
            }

            // Get ACME email for this domain
            let email_key = DomainTlsConfig::redis_key_acme_email(domain);
            let email: Option<String> = redis.get(&email_key).await.ok().flatten();

            let email = match email {
                Some(e) => e,
                None => {
                    warn!("No ACME email configured for {}, skipping renewal", domain);
                    continue;
                }
            };

            // Check if staging
            let staging_key = DomainTlsConfig::redis_key_acme_staging(domain);
            let staging: Option<String> = redis.get(&staging_key).await.ok().flatten();
            let is_staging = staging.as_deref() == Some("true");

            // Create ACME client and renew
            info!("Renewing certificate for {} (staging: {})", domain, is_staging);

            match renew_certificate(
                redis,
                cert_store,
                acme_challenges,
                domain,
                &email,
                is_staging,
            ).await {
                Ok(()) => {
                    info!("Successfully renewed certificate for {}", domain);
                    renewed += 1;

                    // Publish update notification
                    let _ = redis.publish::<(), _, _>(
                        "fh:routes:updates",
                        serde_json::json!({
                            "action": "tls_cert_updated",
                            "domain": domain
                        }).to_string(),
                    ).await;
                }
                Err(e) => {
                    error!("Failed to renew certificate for {}: {}", domain, e);

                    // Update status to error
                    let _ = redis.set::<(), _, _>(
                        DomainTlsConfig::redis_key_status(domain),
                        "error",
                        None,
                        None,
                        false,
                    ).await;

                    // Store error message
                    let _ = redis.set::<(), _, _>(
                        DomainTlsConfig::redis_key_error(domain),
                        &e,
                        None,
                        None,
                        false,
                    ).await;
                }
            }
        }
    }

    Ok(renewed)
}

/// Renew a single certificate
async fn renew_certificate(
    redis: &RedisClient,
    cert_store: &CertStore,
    acme_challenges: &Arc<super::AcmeChallenges>,
    domain: &str,
    email: &str,
    staging: bool,
) -> Result<(), String> {
    // Create ACME client that uses the shared challenges
    let acme_client = AcmeClientWithSharedChallenges::new(acme_challenges.clone());

    acme_client
        .request_certificate(redis, cert_store, domain, email, staging)
        .await
}

/// Request certificate immediately (called via pub/sub tls_acme_request)
pub async fn request_certificate_now(
    redis: &RedisClient,
    cert_store: &CertStore,
    acme_challenges: &Arc<super::AcmeChallenges>,
    domain: &str,
    email: &str,
    staging: bool,
) -> Result<(), String> {
    renew_certificate(redis, cert_store, acme_challenges, domain, email, staging).await
}

/// ACME client wrapper that uses shared challenges
struct AcmeClientWithSharedChallenges {
    challenges: Arc<super::AcmeChallenges>,
}

impl AcmeClientWithSharedChallenges {
    fn new(challenges: Arc<super::AcmeChallenges>) -> Self {
        Self { challenges }
    }

    /// Request a certificate (delegates to main ACME logic with shared challenges)
    async fn request_certificate(
        &self,
        redis: &RedisClient,
        cert_store: &CertStore,
        domain: &str,
        email: &str,
        staging: bool,
    ) -> Result<(), String> {
        use instant_acme::{
            AuthorizationStatus, ChallengeType,
            Identifier, NewOrder, OrderStatus,
        };
        use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, PKCS_ECDSA_P256_SHA256};
        use tokio::time::sleep;

        info!(
            "Renewing {} certificate for {} (email: {})",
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
            super::acme::ACME_STAGING_URL
        } else {
            super::acme::ACME_PRODUCTION_URL
        };

        // Get or create ACME account
        let account = get_or_create_account(redis, email, directory_url).await?;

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
            let challenge = auth
                .challenges
                .iter()
                .find(|c| c.r#type == ChallengeType::Http01)
                .ok_or("No HTTP-01 challenge available")?;

            let token = &challenge.token;
            let key_authorization = order.key_authorization(challenge);
            let key_auth_str = key_authorization.as_str().to_string();

            info!("HTTP-01 challenge for renewal of {}: token={}", domain, token);

            // Register challenge
            self.challenges.add(token, &key_auth_str);

            // Set challenge as ready
            order
                .set_challenge_ready(&challenge.url)
                .await
                .map_err(|e| format!("Failed to set challenge ready: {}", e))?;

            // Wait for validation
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
                        info!("Challenge validated for {} renewal", domain);
                        break;
                    }
                    AuthorizationStatus::Invalid => {
                        self.challenges.remove(token);
                        return Err(format!(
                            "Challenge failed for {} renewal. Make sure the domain points to this server.",
                            domain
                        ));
                    }
                    AuthorizationStatus::Pending => {
                        if attempts >= max_attempts {
                            self.challenges.remove(token);
                            return Err("Challenge validation timed out".to_string());
                        }
                        debug!("Waiting for challenge validation... ({}/{})", attempts, max_attempts);
                    }
                    _ => {}
                }
            }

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

        // Finalize order
        order
            .finalize(csr.der())
            .await
            .map_err(|e| format!("Failed to finalize order: {}", e))?;

        // Wait for certificate
        let mut attempts = 0;
        let max_attempts = 30;
        let cert_chain = loop {
            sleep(Duration::from_secs(2)).await;
            attempts += 1;

            order.refresh()
                .await
                .map_err(|e| format!("Failed to refresh order: {}", e))?;

            match order.state().status {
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

        let cert_pem = cert_chain;
        let key_pem = key_pair.serialize_pem();

        // Store in Redis
        store_certificate(redis, domain, &cert_pem, &key_pem, staging).await?;

        // Update cert store
        cert_store.update(domain, &cert_pem, &key_pem, None)?;

        info!("Certificate renewed and stored for {}", domain);
        Ok(())
    }
}

/// Get or create ACME account (shared logic)
async fn get_or_create_account(
    redis: &RedisClient,
    email: &str,
    directory_url: &str,
) -> Result<instant_acme::Account, String> {
    use instant_acme::{Account, AccountCredentials, NewAccount};

    let account_key = format!("fh:acme:account:{}", email);

    // Try to load existing account
    let existing: Option<String> = redis.get(&account_key).await.ok().flatten();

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
    redis: &RedisClient,
    domain: &str,
    cert_pem: &str,
    key_pem: &str,
    _staging: bool,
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

    // Set new expiry (90 days for Let's Encrypt)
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

    // Update issued timestamp
    let issued_at = chrono::Utc::now().timestamp();
    redis
        .set::<(), _, _>(
            format!("fh:domain:{}:tls:issued_at", domain),
            issued_at.to_string(),
            None,
            None,
            false,
        )
        .await
        .map_err(|e| format!("Failed to set issued_at: {}", e))?;

    // Clear any previous error
    let _ = redis.del::<(), _>(DomainTlsConfig::redis_key_error(domain)).await;

    Ok(())
}
