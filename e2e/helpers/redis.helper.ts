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
}
