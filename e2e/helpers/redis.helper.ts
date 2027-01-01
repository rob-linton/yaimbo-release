import Redis from 'ioredis';
import * as bcrypt from 'bcryptjs';

/**
 * Redis helper for E2E test setup and teardown.
 * Provides methods to directly manipulate Redis for test data management.
 */
export class RedisHelper {
  private redis: Redis;

  constructor(url?: string) {
    this.redis = new Redis(url || process.env.REDIS_URL || 'redis://127.0.0.1:6379');
  }

  /**
   * Verify Redis connection
   */
  async ping(): Promise<string> {
    return this.redis.ping();
  }

  /**
   * Disconnect from Redis
   */
  async disconnect(): Promise<void> {
    await this.redis.quit();
  }

  /**
   * Ensure the system is initialized (skip setup wizard)
   * Sets both fh:initialized and account link to skip setup wizard
   */
  async ensureInitialized(): Promise<void> {
    // Set initialized flag
    await this.redis.set('fh:initialized', 'true');
    await this.redis.set('fh:initialized:timestamp', Date.now().toString());

    // Ensure account is linked (required to skip setup wizard)
    const accountEmail = await this.redis.get('fh:account:email');
    if (!accountEmail) {
      await this.redis.set('fh:account:email', 'test@example.com');
      await this.redis.set('fh:account:customer_id', 'cust_test_global');
      await this.redis.set('fh:account:token', 'mock-global-token');
      await this.redis.set('fh:account:token_expires_at', (Date.now() + 24 * 60 * 60 * 1000).toString());

      // Add to access list
      await this.redis.sadd('fh:access:users', 'cust_test_global');
      await this.redis.hset('fh:access:user:cust_test_global', {
        email: 'test@example.com',
        added_at: Date.now().toString(),
        added_by: 'e2e_setup',
      });
    }
  }

  /**
   * Reset to uninitialized state (for setup wizard tests)
   */
  async resetToUninitialized(): Promise<void> {
    await this.redis.del('fh:initialized');
    await this.redis.del('fh:initialized:timestamp');
    await this.redis.del('fh:account:email');
    await this.redis.del('fh:account:token');
    await this.redis.del('fh:license:status');
  }

  /**
   * Create a bcrypt hash compatible with Dart's dbcrypt
   */
  private hashPassword(password: string): string {
    // Use bcrypt with cost factor 10 (same as Dart dbcrypt default)
    // This generates a proper bcrypt hash that Dart's dbcrypt can verify
    return bcrypt.hashSync(password, 10);
  }

  /**
   * Setup a test tenant with all required keys
   */
  async setupTestTenant(tenantId: string, password: string, options?: {
    email?: string;
    companyName?: string;
    status?: string;
    enabled?: boolean;
  }): Promise<void> {
    const timestamp = Date.now().toString();

    // Add to tenants set
    await this.redis.sadd('fh:tenants', tenantId);

    // Basic tenant keys
    await this.redis.set(`fh:tenant:${tenantId}:enabled`, options?.enabled !== false ? 'true' : 'false');
    await this.redis.set(`fh:tenant:${tenantId}:status`, options?.status || 'active');
    await this.redis.set(`fh:tenant:${tenantId}:created_at`, timestamp);
    await this.redis.set(`fh:tenant:${tenantId}:updated_at`, timestamp);

    // Password hash (simplified for testing)
    // The actual backend uses dbcrypt, but for API tests we can use the raw password
    // since authentication goes through the API
    await this.redis.set(`fh:tenant:${tenantId}:password`, this.hashPassword(password));

    // Metadata
    const metadata: Record<string, string> = {
      quota_preset: '1',
    };
    if (options?.email) metadata.contact_email = options.email;
    if (options?.companyName) metadata.company_name = options.companyName;

    if (Object.keys(metadata).length > 0) {
      await this.redis.hset(`fh:tenant:${tenantId}:metadata`, metadata);
    }

    // Default quota
    await this.redis.hset(`fh:tenant:${tenantId}:quota`, {
      max_routes: '100',
      max_domains: '10',
      max_apikeys: '10',
      max_rps: '1000',
      max_bandwidth: '10737418240', // 10GB
    });

    // Empty config (use defaults)
    await this.redis.hset(`fh:tenant:${tenantId}:config`, { _placeholder: '1' });
    await this.redis.hdel(`fh:tenant:${tenantId}:config`, '_placeholder');
  }

  /**
   * Setup a test user (team member) for a tenant
   */
  async setupTestUser(
    tenantId: string,
    username: string,
    password: string,
    role: 'admin' | 'operator' = 'operator'
  ): Promise<string> {
    const userId = `user-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
    const timestamp = Date.now().toString();

    // Add to tenant users set
    await this.redis.sadd(`fh:tenant:${tenantId}:users`, userId);

    // User data - note: Dart's auth_service expects 'password' field, not 'password_hash'
    await this.redis.hset(`fh:tenant:${tenantId}:user:${userId}`, {
      username,
      password: this.hashPassword(password),
      role,
      enabled: 'true',
      created_at: timestamp,
    });

    return userId;
  }

  /**
   * Check if a user exists by username
   */
  async userExistsByUsername(tenantId: string, username: string): Promise<boolean> {
    // Get all user IDs for the tenant
    const userIds = await this.redis.smembers(`fh:tenant:${tenantId}:users`);

    // Check each user's username
    for (const userId of userIds) {
      const userData = await this.redis.hgetall(`fh:tenant:${tenantId}:user:${userId}`);
      if (userData?.username === username) {
        return true;
      }
    }
    return false;
  }

  /**
   * Get user data by username (including UUID)
   */
  async getUserByUsername(tenantId: string, username: string): Promise<{ userId: string; data: Record<string, string> } | null> {
    // Get all user IDs for the tenant
    const userIds = await this.redis.smembers(`fh:tenant:${tenantId}:users`);

    // Check each user's username
    for (const userId of userIds) {
      const userData = await this.redis.hgetall(`fh:tenant:${tenantId}:user:${userId}`);
      if (userData?.username === username) {
        return { userId, data: userData };
      }
    }
    return null;
  }

  /**
   * Setup a test domain for a tenant
   */
  async setupTestDomain(domain: string, tenantId: string, options?: {
    verified?: boolean;
  }): Promise<void> {
    // Domain to tenant mapping
    await this.redis.set(`fh:domain:${domain}`, tenantId);

    // Add to tenant's domains set
    await this.redis.sadd(`fh:tenant:${tenantId}:domains`, domain);

    // If verified, add to verified set and set timestamp
    if (options?.verified) {
      await this.redis.sadd(`fh:tenant:${tenantId}:domains:verified`, domain);
      await this.redis.set(`fh:domain:${domain}:verified_at`, Date.now().toString());
    }
  }

  /**
   * Setup a test route for a tenant
   */
  async setupTestRoute(tenantId: string, route: {
    id: string;
    host: string;
    pathPrefix: string;
    upstream: string;
    priority?: number;
    enabled?: boolean;
  }): Promise<void> {
    const routeData = JSON.stringify({
      host: route.host,
      path_prefix: route.pathPrefix,
      upstream: route.upstream,
      priority: route.priority || 0,
      enabled: route.enabled !== false,
    });

    await this.redis.hset(`fh:tenant:${tenantId}:routes`, route.id, routeData);
  }

  /**
   * Setup super admin credentials (for yaimbo-web linked account)
   */
  async setupSuperAdmin(email: string): Promise<void> {
    await this.redis.set('fh:account:email', email);
    await this.redis.set('fh:account:customer_id', 'cust_test123');
    await this.redis.set('fh:account:token', 'mock-token-' + Date.now());
    await this.redis.set('fh:account:token_expires_at', (Date.now() + 24 * 60 * 60 * 1000).toString());

    // Add to access list
    await this.redis.sadd('fh:access:users', 'cust_test123');
    await this.redis.hset('fh:access:user:cust_test123', {
      email,
      added_at: Date.now().toString(),
      added_by: 'setup',
    });
  }

  /**
   * Setup license state
   */
  async setupLicense(options?: {
    status?: string;
    tier?: string;
    maxDomains?: number;
    maxTenants?: number;
  }): Promise<void> {
    await this.redis.set('fh:license:status', options?.status || 'active');
    await this.redis.set('fh:license:tier', options?.tier || 'professional');
    await this.redis.set('fh:license:max_domains', (options?.maxDomains || 10).toString());
    await this.redis.set('fh:license:max_tenants', (options?.maxTenants || 5).toString());
    await this.redis.set('fh:license:api_access', 'true');
    await this.redis.set('fh:license:expires_at', (Date.now() + 365 * 24 * 60 * 60 * 1000).toString());
  }

  /**
   * Store a license key if there is none, as API access is read from the key.
   * The signature is a placeholder: it is only checked when a key is uploaded.
   * Returns a function that removes the key again.
   */
  async setupLicenseKey(): Promise<() => Promise<void>> {
    const now = Math.floor(Date.now() / 1000);
    const payload = {
      license_id: 'e2e-license',
      customer: 'E2E',
      email: 'test@example.com',
      tier: 'professional',
      max_domains: 10,
      max_tenants: 5,
      api_access: true,
      issued_at: now,
      expires_at: now + 24 * 60 * 60,
      type: 'monthly',
      version: 2,
    };
    const encode = (text: string) => Buffer.from(text).toString('base64');
    const key = `${encode(JSON.stringify(payload))}.${encode('e2e')}`;
    const created = await this.redis.setnx('fh:license:key', key);
    return async () => {
      if (created) await this.redis.del('fh:license:key');
    };
  }

  /**
   * Delete a test tenant and all associated data
   */
  async cleanupTenant(tenantId: string): Promise<void> {
    // Get all domains for this tenant
    const domains = await this.redis.smembers(`fh:tenant:${tenantId}:domains`);

    // Delete domain keys
    for (const domain of domains) {
      await this.redis.del(`fh:domain:${domain}`);
      await this.redis.del(`fh:domain:${domain}:verified_at`);
      await this.redis.del(`fh:domain:${domain}:verify:token`);

      // TLS keys
      const tlsKeys = await this.redis.keys(`fh:domain:${domain}:tls:*`);
      if (tlsKeys.length > 0) {
        await this.redis.del(...tlsKeys);
      }
    }

    // Delete all tenant keys
    const tenantKeys = await this.redis.keys(`fh:tenant:${tenantId}:*`);
    if (tenantKeys.length > 0) {
      await this.redis.del(...tenantKeys);
    }

    // Remove from tenants set
    await this.redis.srem('fh:tenants', tenantId);
  }

  /**
   * Delete a test domain
   */
  async cleanupDomain(domain: string, tenantId?: string): Promise<void> {
    // Get tenant if not provided
    if (!tenantId) {
      tenantId = await this.redis.get(`fh:domain:${domain}`) || undefined;
    }

    // Remove from tenant's domains
    if (tenantId) {
      await this.redis.srem(`fh:tenant:${tenantId}:domains`, domain);
      await this.redis.srem(`fh:tenant:${tenantId}:domains:verified`, domain);
    }

    // Delete domain keys
    await this.redis.del(`fh:domain:${domain}`);
    await this.redis.del(`fh:domain:${domain}:verified_at`);
    await this.redis.del(`fh:domain:${domain}:verify:token`);

    // TLS keys
    const tlsKeys = await this.redis.keys(`fh:domain:${domain}:tls:*`);
    if (tlsKeys.length > 0) {
      await this.redis.del(...tlsKeys);
    }
  }

  /**
   * Cleanup all test data (tenants starting with 'test-')
   */
  async cleanupAllTestData(): Promise<void> {
    const tenants = await this.redis.smembers('fh:tenants');

    for (const tenantId of tenants) {
      if (tenantId.startsWith('test-')) {
        await this.cleanupTenant(tenantId);
      }
    }
  }

  /**
   * Get raw Redis value (for debugging)
   */
  async get(key: string): Promise<string | null> {
    return this.redis.get(key);
  }

  /**
   * Set raw Redis value (for debugging)
   */
  async set(key: string, value: string): Promise<void> {
    await this.redis.set(key, value);
  }

  /**
   * Delete raw Redis key
   */
  async del(key: string): Promise<void> {
    await this.redis.del(key);
  }

  /**
   * Check if a key exists
   */
  async exists(key: string): Promise<boolean> {
    return (await this.redis.exists(key)) === 1;
  }

  // ==========================================================================
  // API Key Management
  // ==========================================================================

  /**
   * Create a tenant API key
   */
  async createApiKey(tenantId: string, name: string): Promise<{ keyId: string; key: string }> {
    const keyId = `key-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
    const key = `fh_key_${Math.random().toString(36).slice(2)}${Math.random().toString(36).slice(2)}`;
    const keyHash = await this.hashApiKey(key);

    // Add to tenant's API keys
    await this.redis.sadd(`fh:tenant:${tenantId}:apikeys`, keyId);
    await this.redis.hset(`fh:tenant:${tenantId}:apikey:${keyId}`, {
      name,
      created_at: Date.now().toString(),
      key_hash: keyHash,
    });

    // Reverse lookup
    await this.redis.set(`fh:apikey:${keyHash}`, tenantId);

    return { keyId, key };
  }

  /**
   * Create a super-admin API key
   */
  async createSuperAdminApiKey(name: string): Promise<{ keyId: string; key: string }> {
    const keyId = `key-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
    const key = `fh_admin_${Math.random().toString(36).slice(2)}${Math.random().toString(36).slice(2)}`;
    const keyHash = await this.hashApiKey(key);

    // Add to admin API keys
    await this.redis.sadd('fh:admin:apikeys', keyId);
    await this.redis.hset(`fh:admin:apikey:${keyId}`, {
      name,
      created_at: Date.now().toString(),
      key_hash: keyHash,
    });

    // Reverse lookup (super admin marker)
    await this.redis.set(`fh:apikey:${keyHash}`, '__super__');

    return { keyId, key };
  }

  private async hashApiKey(key: string): Promise<string> {
    const crypto = await import('crypto');
    return crypto.createHash('sha256').update(key).digest('hex');
  }

  // ==========================================================================
  // CRS/WAF Configuration
  // ==========================================================================

  /**
   * Setup CRS configuration for a tenant
   */
  async setupCrsConfig(tenantId: string, config: {
    enabled?: boolean;
    mode?: 'off' | 'warn' | 'block';
    paranoiaLevel?: number;
    anomalyThreshold?: number;
    performanceTier?: 'essential' | 'balanced' | 'comprehensive';
  } = {}): Promise<void> {
    const prefix = `fh:tenant:${tenantId}:crs`;

    await this.redis.set(`${prefix}:enabled`, (config.enabled !== false).toString());
    await this.redis.set(`${prefix}:mode`, config.mode || 'warn');
    await this.redis.set(`${prefix}:paranoia_level`, (config.paranoiaLevel || 1).toString());
    await this.redis.set(`${prefix}:anomaly_threshold`, (config.anomalyThreshold || 5).toString());
    await this.redis.set(`${prefix}:performance_tier`, config.performanceTier || 'balanced');

    // Default enabled phases
    await this.redis.sadd(`${prefix}:enabled_phases`, '1', '2');
  }

  /**
   * Add a CRS rule exclusion
   */
  async addCrsExclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:crs:exclusions`, ruleId);
  }

  /**
   * Add a CRS rule inclusion (force-enable)
   */
  async addCrsInclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:crs:inclusions`, ruleId);
  }

  /**
   * Add a CRS path whitelist entry
   */
  async addCrsWhitelist(tenantId: string, path: string): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:crs:whitelist`, path);
  }

  // ==========================================================================
  // DoS Protection Configuration
  // ==========================================================================

  /**
   * Setup DoS configuration for a tenant
   */
  async setupDosConfig(tenantId: string, config: {
    enabled?: boolean;
    mode?: 'off' | 'warn' | 'throttle' | 'block';
    ipBurstLimit?: number;
    ipSustainedLimit?: number;
    tenantLimit?: number;
    autoBlockThreshold?: number;
    autoBlockDurationSecs?: number;
  } = {}): Promise<void> {
    await this.redis.hset(`fh:tenant:${tenantId}:dos:config`, {
      enabled: (config.enabled !== false).toString(),
      mode: config.mode || 'warn',
      ip_burst_limit: (config.ipBurstLimit || 100).toString(),
      ip_sustained_limit: (config.ipSustainedLimit || 1000).toString(),
      tenant_limit: (config.tenantLimit || 10000).toString(),
      auto_block_threshold: (config.autoBlockThreshold || 5).toString(),
      auto_block_duration_secs: (config.autoBlockDurationSecs || 3600).toString(),
    });
  }

  /**
   * Add an IP to DoS block list
   */
  async addDosBlock(tenantId: string, ip: string, reason: string = 'manual'): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:dos:blocked`, ip);
    await this.redis.hset(`fh:tenant:${tenantId}:dos:blocked:meta:${ip}`, {
      reason,
      blocked_at: Date.now().toString(),
      expires_at: (Date.now() + 3600 * 1000).toString(),
      penalty_level: '1',
    });
  }

  // ==========================================================================
  // Bot Protection Configuration
  // ==========================================================================

  /**
   * Setup bot protection for a tenant
   */
  async setupBotProtection(tenantId: string, config: {
    categories?: string[];
    autoBlockMode?: 'off' | 'warn' | 'block';
    autoBlockThreshold?: number;
    autoBlockDurationHours?: number;
  } = {}): Promise<void> {
    const prefix = `fh:tenant:${tenantId}:bot_protection`;

    // Enable categories
    if (config.categories && config.categories.length > 0) {
      await this.redis.sadd(`${prefix}:categories`, ...config.categories);
    }

    // Auto-block config
    await this.redis.hset(`${prefix}:auto_block_config`, {
      mode: config.autoBlockMode || 'off',
      threshold: (config.autoBlockThreshold || 25).toString(),
      duration_hours: (config.autoBlockDurationHours || 24).toString(),
      reset_mode: 'daily',
      last_reset: Date.now().toString(),
    });
  }

  /**
   * Add a bot whitelist entry
   */
  async addBotWhitelist(tenantId: string, entry: string): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:bot_protection:whitelist`, entry);
  }

  // ==========================================================================
  // Trust System Configuration
  // ==========================================================================

  /**
   * Setup trust system for a tenant
   */
  async setupTrustConfig(tenantId: string, config: {
    enabled?: boolean;
    promoteThreshold?: number;
    recoveryCooldownSecs?: number;
    behavioralEnabled?: boolean;
  } = {}): Promise<void> {
    await this.redis.hset(`fh:tenant:${tenantId}:trust:config`, {
      enabled: (config.enabled !== false).toString(),
      level_0_adjustment: '3',
      level_1_adjustment: '0',
      level_2_adjustment: '5',
      level_3_adjustment: '-2',
      promote_threshold: (config.promoteThreshold || 100).toString(),
      recovery_cooldown_secs: (config.recoveryCooldownSecs || 1800).toString(),
      behavioral_enabled: (config.behavioralEnabled !== false).toString(),
      cross_system_enabled: 'true',
    });
  }

  // ==========================================================================
  // Global Whitelist
  // ==========================================================================

  /**
   * Add a global whitelist entry for a tenant
   */
  async addWhitelistEntry(tenantId: string, entry: string, note?: string): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:whitelist`, entry);
    if (note) {
      await this.redis.hset(`fh:tenant:${tenantId}:whitelist:metadata`, entry, JSON.stringify({
        note,
        added_at: Date.now().toString(),
        added_by: 'e2e_test',
      }));
    }
  }

  // ==========================================================================
  // IP Blocking
  // ==========================================================================

  /**
   * Add an IP to permanent blocklist
   */
  async addToBlocklist(tenantId: string, ip: string, reason: string = 'test'): Promise<void> {
    await this.redis.sadd(`fh:tenant:${tenantId}:blocklist`, ip);
    await this.redis.hset(`fh:tenant:${tenantId}:blocklist:meta:${ip}`, {
      reason,
      blocked_at: Date.now().toString(),
      blocked_by: 'e2e_test',
    });
  }

  // ==========================================================================
  // Metrics
  // ==========================================================================

  /**
   * Setup test metrics for a tenant
   */
  async setupMetrics(tenantId: string, metrics: {
    requests?: number;
    bytesIn?: number;
    bytesOut?: number;
    status2xx?: number;
    status4xx?: number;
    status5xx?: number;
    errors?: number;
  } = {}): Promise<void> {
    const prefix = `fh:tenant:${tenantId}:metrics`;

    await this.redis.set(`${prefix}:requests`, (metrics.requests || 1000).toString());
    await this.redis.set(`${prefix}:bytes:in`, (metrics.bytesIn || 1000000).toString());
    await this.redis.set(`${prefix}:bytes:out`, (metrics.bytesOut || 5000000).toString());
    await this.redis.set(`${prefix}:status:2xx`, (metrics.status2xx || 900).toString());
    await this.redis.set(`${prefix}:status:4xx`, (metrics.status4xx || 80).toString());
    await this.redis.set(`${prefix}:status:5xx`, (metrics.status5xx || 20).toString());
    await this.redis.set(`${prefix}:errors:proxy`, (metrics.errors || 10).toString());
    await this.redis.set(`${prefix}:latency:sum`, '5000');
    await this.redis.set(`${prefix}:latency:count`, (metrics.requests || 1000).toString());
  }

  /**
   * Setup global metrics
   */
  async setupGlobalMetrics(metrics: {
    requests?: number;
    bytesIn?: number;
    bytesOut?: number;
  } = {}): Promise<void> {
    await this.redis.set('fh:metrics:total:requests', (metrics.requests || 10000).toString());
    await this.redis.set('fh:metrics:total:bytes:in', (metrics.bytesIn || 10000000).toString());
    await this.redis.set('fh:metrics:total:bytes:out', (metrics.bytesOut || 50000000).toString());
    await this.redis.set('fh:metrics:health', 'ok');
  }

  // ==========================================================================
  // Billing (Agency Tier)
  // ==========================================================================

  /**
   * Setup billing configuration
   */
  async setupBillingConfig(config: {
    enabled?: boolean;
    currency?: string;
    bandwidthOverageEnabled?: boolean;
    bandwidthOveragePricePerGb?: number;
    rpsOverageEnabled?: boolean;
    rpsOveragePricePer100Rps?: number;
  } = {}): Promise<void> {
    await this.redis.hset('fh:billing:config', {
      enabled: (config.enabled !== false).toString(),
      currency: config.currency || 'USD',
      bandwidth_overage_enabled: (config.bandwidthOverageEnabled !== false).toString(),
      bandwidth_overage_price_per_gb: (config.bandwidthOveragePricePerGb || 10).toString(),
      rps_overage_enabled: (config.rpsOverageEnabled !== false).toString(),
      rps_overage_price_per_100_rps: (config.rpsOveragePricePer100Rps || 5).toString(),
    });
  }

  /**
   * Setup invoice configuration
   */
  async setupInvoiceConfig(config: {
    companyName?: string;
    companyAddress?: string;
    companyEmail?: string;
    invoicePrefix?: string;
  } = {}): Promise<void> {
    await this.redis.hset('fh:billing:invoice_config', {
      company_name: config.companyName || 'Test Agency',
      company_address: config.companyAddress || '123 Test St',
      company_email: config.companyEmail || 'billing@test.com',
      invoice_prefix: config.invoicePrefix || 'INV-',
      auto_send_emails: 'false',
    });
  }

  /**
   * Setup quota presets
   */
  async setupQuotaPresets(): Promise<void> {
    const presets = {
      '1': JSON.stringify({ name: 'Starter', max_domains: 1, max_rps: 100, max_bandwidth: 10737418240, price_monthly: 1000, price_yearly: 10000 }),
      '2': JSON.stringify({ name: 'Growth', max_domains: 5, max_rps: 500, max_bandwidth: 107374182400, price_monthly: 5000, price_yearly: 50000 }),
      '3': JSON.stringify({ name: 'Business', max_domains: 25, max_rps: 2000, max_bandwidth: 536870912000, price_monthly: 15000, price_yearly: 150000 }),
      '4': JSON.stringify({ name: 'Unlimited', max_domains: 0, max_rps: 0, max_bandwidth: 0, price_monthly: 50000, price_yearly: 500000 }),
    };

    for (const [level, value] of Object.entries(presets)) {
      await this.redis.hset('fh:quota:presets', level, value);
    }
  }

  // ==========================================================================
  // AI Assistant
  // ==========================================================================

  /**
   * Setup AI assistant for a tenant
   */
  async setupAiAssistant(tenantId: string, config: {
    enabled?: boolean;
    mode?: 'plan' | 'ask' | 'auto';
    proactiveEnabled?: boolean;
    proactiveFrequency?: 'hourly' | 'daily' | 'weekly';
  } = {}): Promise<void> {
    const prefix = `fh:tenant:${tenantId}:ai_assistant`;

    await this.redis.set(`${prefix}:enabled`, (config.enabled !== false).toString());
    await this.redis.set(`${prefix}:mode`, config.mode || 'ask');

    if (config.proactiveEnabled) {
      await this.redis.set(`${prefix}:proactive:enabled`, 'true');
      await this.redis.set(`${prefix}:proactive:frequency`, config.proactiveFrequency || 'daily');
    }
  }

  /**
   * Setup AI API key (super-admin)
   */
  async setupAiApiKey(apiKey: string): Promise<void> {
    await this.redis.set('fh:config:ai:api_key', apiKey);
    await this.redis.set('fh:config:ai:updated_at', Date.now().toString());
  }

  // ==========================================================================
  // Notifications
  // ==========================================================================

  /**
   * Create a test notification
   */
  async createNotification(data: {
    type: string;
    message: string;
    tenantId?: string;
  }): Promise<string> {
    const id = `notif-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;

    await this.redis.hset(`fh:notification:${id}`, {
      id,
      type: data.type,
      message: data.message,
      created_at: Date.now().toString(),
      read: 'false',
      ...(data.tenantId && { tenant_id: data.tenantId }),
    });

    await this.redis.lpush('fh:notifications:pending', id);
    await this.redis.incr('fh:notifications:unread_count');

    return id;
  }

  // ==========================================================================
  // GeoIP
  // ==========================================================================

  /**
   * Setup GeoIP settings
   */
  async setupGeoIpSettings(accountId: string, licenseKey: string): Promise<void> {
    await this.redis.hset('fh:geo:settings', {
      account_id: accountId,
      license_key: licenseKey,
    });
    await this.redis.set('fh:geo:status', 'not_configured');
  }

  // ==========================================================================
  // Global Defaults
  // ==========================================================================

  /**
   * Setup global config defaults
   */
  async setupGlobalDefaults(config: {
    deadUpstreamCooldown?: number;
    failuresUntilDead?: number;
    maxRetries?: number;
    maxBodySize?: number;
  } = {}): Promise<void> {
    await this.redis.hset('fh:config:defaults', {
      dead_upstream_cooldown: (config.deadUpstreamCooldown || 30).toString(),
      failures_until_dead: (config.failuresUntilDead || 3).toString(),
      max_retries: (config.maxRetries || 1).toString(),
      max_body_size: (config.maxBodySize || 10485760).toString(),
    });
  }

  /**
   * Setup global DoS defaults
   */
  async setupGlobalDosDefaults(config: {
    mode?: string;
    ipBurstLimit?: number;
    ipSustainedLimit?: number;
  } = {}): Promise<void> {
    await this.redis.hset('fh:config:dos:defaults', {
      mode: config.mode || 'warn',
      ip_burst_limit: (config.ipBurstLimit || 100).toString(),
      ip_sustained_limit: (config.ipSustainedLimit || 1000).toString(),
    });
  }

  // ==========================================================================
  // TLS Configuration
  // ==========================================================================

  /**
   * Setup TLS for a domain
   */
  async setupTls(domain: string, config: {
    mode?: 'off' | 'acme' | 'custom';
    status?: 'pending' | 'active' | 'expired' | 'error';
    expiresAt?: number;
  } = {}): Promise<void> {
    const prefix = `fh:domain:${domain}:tls`;

    await this.redis.set(`${prefix}:mode`, config.mode || 'off');
    if (config.mode && config.mode !== 'off') {
      await this.redis.set(`${prefix}:status`, config.status || 'pending');
      if (config.expiresAt) {
        await this.redis.set(`${prefix}:expires_at`, config.expiresAt.toString());
      }
    }
  }

  // ==========================================================================
  // Hash and Set Operations
  // ==========================================================================

  /**
   * Get all fields from a hash
   */
  async hgetall(key: string): Promise<Record<string, string>> {
    return this.redis.hgetall(key);
  }

  /**
   * Set hash fields
   */
  async hset(key: string, data: Record<string, string>): Promise<void> {
    await this.redis.hset(key, data);
  }

  /**
   * Get set members
   */
  async smembers(key: string): Promise<string[]> {
    return this.redis.smembers(key);
  }

  /**
   * Add to a set
   */
  async sadd(key: string, ...members: string[]): Promise<void> {
    await this.redis.sadd(key, ...members);
  }

  /**
   * Remove from a set
   */
  async srem(key: string, ...members: string[]): Promise<void> {
    await this.redis.srem(key, ...members);
  }

  /**
   * Get keys matching a pattern
   */
  async keys(pattern: string): Promise<string[]> {
    return this.redis.keys(pattern);
  }

  /**
   * Check if a member exists in a set
   */
  async sismember(key: string, member: string): Promise<number> {
    return this.redis.sismember(key, member);
  }

  /**
   * Get cardinality (size) of a set
   */
  async scard(key: string): Promise<number> {
    return this.redis.scard(key);
  }

  /**
   * Push to the left of a list
   */
  async lpush(key: string, ...values: string[]): Promise<number> {
    return this.redis.lpush(key, ...values);
  }

  /**
   * Remove elements from a list
   */
  async lrem(key: string, count: number, value: string): Promise<number> {
    return this.redis.lrem(key, count, value);
  }

  /**
   * Increment a key
   */
  async incr(key: string): Promise<number> {
    return this.redis.incr(key);
  }

  /**
   * Decrement a key
   */
  async decr(key: string): Promise<number> {
    return this.redis.decr(key);
  }

  /**
   * Get a hash field
   */
  async hget(key: string, field: string): Promise<string | null> {
    return this.redis.hget(key, field);
  }

  /**
   * Increment by a specific value
   */
  async incrby(key: string, increment: number): Promise<number> {
    return this.redis.incrby(key, increment);
  }
}
