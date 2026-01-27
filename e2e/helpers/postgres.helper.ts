/**
 * PostgreSQL Helper for yaimbo-web E2E tests
 *
 * Provides direct database access for test setup, cleanup, and verification.
 */

import { Pool, PoolClient } from 'pg';

// ============================================================================
// Type Definitions
// ============================================================================

export interface Customer {
  id: string;
  email: string;
  password_hash: string | null;
  stripe_customer_id: string | null;
  created_at: Date;
  is_developer: boolean;
  email_verified: boolean;
  verification_token: string | null;
  verification_token_expires_at: Date | null;
  verification_resend_count: number;
  verification_resend_reset_at: Date | null;
  pending_instance_id: string | null;
  refresh_token: string | null;
  refresh_token_expires_at: Date | null;
}

export interface License {
  id: string;
  customer_id: string;
  license_key: string;
  max_domains: number;
  issued_at: Date;
  expires_at: Date;
  type: string;
  status: string;
  stripe_subscription_id: string | null;
  stripe_subscription_item_id: string | null;
  bound_instance_id: string | null;
  bound_at: Date | null;
  tier: string;
  max_tenants: number;
  api_access: boolean;
}

export interface InstanceReport {
  id: string;
  license_id: string;
  instance_id: string;
  reported_at: Date;
  domain_count: number;
  total_requests: number;
  total_bytes_in: number;
  total_bytes_out: number;
  domains: unknown[] | null;
}

export interface RenewalNotification {
  notification_key: string;
  sent_at: Date;
}

// ============================================================================
// PostgresHelper
// ============================================================================

export class PostgresHelper {
  private pool: Pool | null = null;

  constructor(private connectionString: string = process.env.DATABASE_URL || 'postgres://test:test@localhost:5432/yaimbo_test') {}

  /**
   * Connect to the database
   */
  async connect(): Promise<void> {
    this.pool = new Pool({
      connectionString: this.connectionString,
      max: 5,
      idleTimeoutMillis: 30000,
      connectionTimeoutMillis: 5000,
    });

    // Test connection
    const client = await this.pool.connect();
    client.release();
  }

  /**
   * Disconnect from the database
   */
  async disconnect(): Promise<void> {
    if (this.pool) {
      await this.pool.end();
      this.pool = null;
    }
  }

  /**
   * Test database connectivity
   */
  async ping(): Promise<boolean> {
    if (!this.pool) throw new Error('Not connected to database');

    try {
      const result = await this.pool.query('SELECT 1');
      return result.rows.length > 0;
    } catch {
      return false;
    }
  }

  /**
   * Get a client for transactions
   */
  async getClient(): Promise<PoolClient> {
    if (!this.pool) throw new Error('Not connected to database');
    return this.pool.connect();
  }

  // ==========================================================================
  // Schema Initialization
  // ==========================================================================

  /**
   * Initialize database schema (safe to call multiple times)
   */
  async initSchema(): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query(`
      CREATE TABLE IF NOT EXISTS customers (
        id UUID PRIMARY KEY,
        email VARCHAR(255) UNIQUE NOT NULL,
        password_hash VARCHAR(255),
        stripe_customer_id VARCHAR(255),
        created_at TIMESTAMP NOT NULL DEFAULT NOW(),
        is_developer BOOLEAN DEFAULT FALSE,
        email_verified BOOLEAN DEFAULT FALSE,
        verification_token VARCHAR(255),
        verification_token_expires_at TIMESTAMP,
        verification_resend_count INT DEFAULT 0,
        verification_resend_reset_at TIMESTAMP,
        pending_instance_id VARCHAR(255),
        refresh_token VARCHAR(255),
        refresh_token_expires_at TIMESTAMP
      );

      CREATE TABLE IF NOT EXISTS licenses (
        id UUID PRIMARY KEY,
        customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
        license_key TEXT NOT NULL,
        max_domains INT NOT NULL,
        issued_at TIMESTAMP NOT NULL,
        expires_at TIMESTAMP NOT NULL,
        type VARCHAR(50) NOT NULL,
        status VARCHAR(50) NOT NULL DEFAULT 'active',
        stripe_subscription_id VARCHAR(255),
        stripe_subscription_item_id VARCHAR(255),
        bound_instance_id VARCHAR(255),
        bound_at TIMESTAMP,
        tier VARCHAR(50) NOT NULL DEFAULT 'professional',
        max_tenants INT NOT NULL DEFAULT 2,
        api_access BOOLEAN NOT NULL DEFAULT TRUE
      );

      CREATE TABLE IF NOT EXISTS instance_reports (
        id UUID PRIMARY KEY,
        license_id UUID NOT NULL REFERENCES licenses(id) ON DELETE CASCADE,
        instance_id VARCHAR(255) NOT NULL,
        reported_at TIMESTAMP NOT NULL,
        domain_count INT NOT NULL,
        total_requests BIGINT NOT NULL,
        total_bytes_in BIGINT NOT NULL,
        total_bytes_out BIGINT NOT NULL,
        domains JSONB
      );

      CREATE TABLE IF NOT EXISTS renewal_notifications (
        notification_key VARCHAR(255) PRIMARY KEY,
        sent_at TIMESTAMP NOT NULL
      );

      CREATE INDEX IF NOT EXISTS idx_licenses_customer_id ON licenses(customer_id);
      CREATE INDEX IF NOT EXISTS idx_licenses_bound_instance_id ON licenses(bound_instance_id);
      CREATE INDEX IF NOT EXISTS idx_instance_reports_license_id ON instance_reports(license_id);
      CREATE INDEX IF NOT EXISTS idx_instance_reports_reported_at ON instance_reports(reported_at);
    `);
  }

  // ==========================================================================
  // Cleanup Methods
  // ==========================================================================

  /**
   * Clear all test data from the database
   */
  async cleanupTestData(): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    // Delete in order to respect foreign keys
    await this.pool.query('DELETE FROM instance_reports');
    await this.pool.query('DELETE FROM renewal_notifications');
    await this.pool.query('DELETE FROM licenses');
    await this.pool.query('DELETE FROM customers');
  }

  /**
   * Clear test data matching a pattern
   */
  async cleanupByEmailPattern(pattern: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    // Delete licenses first (foreign key constraint)
    await this.pool.query(
      'DELETE FROM licenses WHERE customer_id IN (SELECT id FROM customers WHERE email LIKE $1)',
      [pattern]
    );

    // Then delete customers
    await this.pool.query('DELETE FROM customers WHERE email LIKE $1', [pattern]);
  }

  // ==========================================================================
  // Customer Methods
  // ==========================================================================

  /**
   * Create a test customer with verified email
   */
  async setupTestCustomer(
    email: string,
    passwordHash: string,
    options: {
      isDeveloper?: boolean;
      emailVerified?: boolean;
      stripeCustomerId?: string;
    } = {}
  ): Promise<string> {
    if (!this.pool) throw new Error('Not connected to database');

    const { v4: uuid } = await import('uuid');
    const customerId = uuid();

    await this.pool.query(
      `INSERT INTO customers (id, email, password_hash, is_developer, email_verified, stripe_customer_id, created_at)
       VALUES ($1, $2, $3, $4, $5, $6, NOW())`,
      [
        customerId,
        email,
        passwordHash,
        options.isDeveloper ?? false,
        options.emailVerified ?? true,
        options.stripeCustomerId ?? null,
      ]
    );

    return customerId;
  }

  /**
   * Create a developer customer (with admin access)
   */
  async setupDeveloperCustomer(email: string, passwordHash: string): Promise<string> {
    return this.setupTestCustomer(email, passwordHash, { isDeveloper: true, emailVerified: true });
  }

  /**
   * Get customer by email
   */
  async getCustomerByEmail(email: string): Promise<Customer | null> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query('SELECT * FROM customers WHERE email = $1', [email]);
    return result.rows[0] || null;
  }

  /**
   * Get customer by ID
   */
  async getCustomerById(id: string): Promise<Customer | null> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query('SELECT * FROM customers WHERE id = $1', [id]);
    return result.rows[0] || null;
  }

  /**
   * Verify customer email
   */
  async verifyEmail(email: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query('UPDATE customers SET email_verified = true WHERE email = $1', [email]);
  }

  /**
   * Get verification token for an email
   */
  async getVerificationToken(email: string): Promise<string | null> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(
      'SELECT verification_token FROM customers WHERE email = $1',
      [email]
    );
    return result.rows[0]?.verification_token || null;
  }

  /**
   * Set verification token for testing
   */
  async setVerificationToken(email: string, token: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query(
      `UPDATE customers
       SET verification_token = $2,
           verification_token_expires_at = NOW() + INTERVAL '24 hours'
       WHERE email = $1`,
      [email, token]
    );
  }

  /**
   * Delete customer and all related data
   */
  async deleteCustomer(email: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    // Cascades to licenses and instance_reports due to ON DELETE CASCADE
    await this.pool.query('DELETE FROM customers WHERE email = $1', [email]);
  }

  // ==========================================================================
  // License Methods
  // ==========================================================================

  /**
   * Create a test license
   */
  async setupTestLicense(
    customerId: string,
    options: {
      tier?: string;
      maxDomains?: number;
      maxTenants?: number;
      apiAccess?: boolean;
      status?: string;
      type?: string;
      expiresInDays?: number;
      boundInstanceId?: string;
    } = {}
  ): Promise<string> {
    if (!this.pool) throw new Error('Not connected to database');

    const { v4: uuid } = await import('uuid');
    const licenseId = uuid();

    const expiresAt = new Date();
    expiresAt.setDate(expiresAt.getDate() + (options.expiresInDays ?? 365));

    // Generate a placeholder license key (in real usage, this would be Ed25519 signed)
    const licenseKey = `test_license_${licenseId}`;

    await this.pool.query(
      `INSERT INTO licenses
       (id, customer_id, license_key, max_domains, max_tenants, tier, api_access,
        status, type, issued_at, expires_at, bound_instance_id, bound_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, NOW(), $10, $11, $12)`,
      [
        licenseId,
        customerId,
        licenseKey,
        options.maxDomains ?? 10,
        options.maxTenants ?? 2,
        options.tier ?? 'professional',
        options.apiAccess ?? true,
        options.status ?? 'active',
        options.type ?? 'yearly',
        expiresAt,
        options.boundInstanceId ?? null,
        options.boundInstanceId ? new Date() : null,
      ]
    );

    return licenseId;
  }

  /**
   * Get license by ID
   */
  async getLicenseById(id: string): Promise<License | null> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query('SELECT * FROM licenses WHERE id = $1', [id]);
    return result.rows[0] || null;
  }

  /**
   * Get licenses by customer ID
   */
  async getLicensesByCustomerId(customerId: string): Promise<License[]> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query('SELECT * FROM licenses WHERE customer_id = $1', [customerId]);
    return result.rows;
  }

  /**
   * Update license status
   */
  async updateLicenseStatus(licenseId: string, status: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query('UPDATE licenses SET status = $2 WHERE id = $1', [licenseId, status]);
  }

  /**
   * Bind license to instance
   */
  async bindLicense(licenseId: string, instanceId: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query(
      'UPDATE licenses SET bound_instance_id = $2, bound_at = NOW() WHERE id = $1',
      [licenseId, instanceId]
    );
  }

  /**
   * Release license from instance
   */
  async releaseLicense(licenseId: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query(
      'UPDATE licenses SET bound_instance_id = NULL, bound_at = NULL WHERE id = $1',
      [licenseId]
    );
  }

  /**
   * Get licenses expiring soon
   */
  async getExpiringLicenses(days: number = 7): Promise<License[]> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(
      `SELECT * FROM licenses
       WHERE status = 'active'
         AND expires_at <= NOW() + INTERVAL '1 day' * $1
         AND expires_at > NOW()
       ORDER BY expires_at`,
      [days]
    );
    return result.rows;
  }

  // ==========================================================================
  // Instance Reports Methods
  // ==========================================================================

  /**
   * Create a test instance report
   */
  async createInstanceReport(
    licenseId: string,
    instanceId: string,
    data: {
      domainCount?: number;
      totalRequests?: number;
      totalBytesIn?: number;
      totalBytesOut?: number;
      domains?: unknown[];
    } = {}
  ): Promise<string> {
    if (!this.pool) throw new Error('Not connected to database');

    const { v4: uuid } = await import('uuid');
    const reportId = uuid();

    await this.pool.query(
      `INSERT INTO instance_reports
       (id, license_id, instance_id, reported_at, domain_count, total_requests,
        total_bytes_in, total_bytes_out, domains)
       VALUES ($1, $2, $3, NOW(), $4, $5, $6, $7, $8)`,
      [
        reportId,
        licenseId,
        instanceId,
        data.domainCount ?? 1,
        data.totalRequests ?? 1000,
        data.totalBytesIn ?? 50000,
        data.totalBytesOut ?? 150000,
        data.domains ? JSON.stringify(data.domains) : null,
      ]
    );

    return reportId;
  }

  /**
   * Get instance reports by license ID
   */
  async getInstanceReports(licenseId: string): Promise<InstanceReport[]> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(
      'SELECT * FROM instance_reports WHERE license_id = $1 ORDER BY reported_at DESC',
      [licenseId]
    );
    return result.rows;
  }

  /**
   * Get recent instance reports
   */
  async getRecentReports(hours: number = 24): Promise<InstanceReport[]> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(
      `SELECT * FROM instance_reports
       WHERE reported_at > NOW() - INTERVAL '1 hour' * $1
       ORDER BY reported_at DESC`,
      [hours]
    );
    return result.rows;
  }

  // ==========================================================================
  // Renewal Notifications Methods
  // ==========================================================================

  /**
   * Record a sent notification
   */
  async recordNotification(notificationKey: string): Promise<void> {
    if (!this.pool) throw new Error('Not connected to database');

    await this.pool.query(
      'INSERT INTO renewal_notifications (notification_key, sent_at) VALUES ($1, NOW())',
      [notificationKey]
    );
  }

  /**
   * Check if notification was already sent
   */
  async wasNotificationSent(notificationKey: string): Promise<boolean> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(
      'SELECT 1 FROM renewal_notifications WHERE notification_key = $1',
      [notificationKey]
    );
    return result.rows.length > 0;
  }

  // ==========================================================================
  // Statistics Methods
  // ==========================================================================

  /**
   * Get database statistics
   */
  async getStats(): Promise<{
    customerCount: number;
    licenseCount: number;
    activeLicenseCount: number;
    reportCount: number;
  }> {
    if (!this.pool) throw new Error('Not connected to database');

    const [customers, licenses, activeLicenses, reports] = await Promise.all([
      this.pool.query('SELECT COUNT(*) FROM customers'),
      this.pool.query('SELECT COUNT(*) FROM licenses'),
      this.pool.query("SELECT COUNT(*) FROM licenses WHERE status = 'active'"),
      this.pool.query('SELECT COUNT(*) FROM instance_reports'),
    ]);

    return {
      customerCount: parseInt(customers.rows[0].count),
      licenseCount: parseInt(licenses.rows[0].count),
      activeLicenseCount: parseInt(activeLicenses.rows[0].count),
      reportCount: parseInt(reports.rows[0].count),
    };
  }

  // ==========================================================================
  // Raw Query Access
  // ==========================================================================

  /**
   * Execute a raw query (for advanced testing scenarios)
   */
  async query<T = unknown>(sql: string, params?: unknown[]): Promise<T[]> {
    if (!this.pool) throw new Error('Not connected to database');

    const result = await this.pool.query(sql, params);
    return result.rows as T[];
  }

  /**
   * Execute a raw query returning a single row
   */
  async queryOne<T = unknown>(sql: string, params?: unknown[]): Promise<T | null> {
    const rows = await this.query<T>(sql, params);
    return rows[0] || null;
  }
}
