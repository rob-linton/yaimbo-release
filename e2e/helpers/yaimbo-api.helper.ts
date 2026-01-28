/**
 * Yaimbo-Web API Client
 *
 * Type-safe API client for yaimbo-web portal REST API endpoints.
 * Used for E2E testing of the license portal.
 */

import { request, APIRequestContext } from '@playwright/test';

// ============================================================================
// Type Definitions
// ============================================================================

export interface AuthResponse {
  token: string;
  refreshToken?: string;
  expiresAt?: number;
  customer?: Customer;
}

export interface Customer {
  id: string;
  email: string;
  emailVerified: boolean;
  isDeveloper: boolean;
  createdAt: string;
  stripeCustomerId?: string;
}

export interface License {
  id: string;
  customerId: string;
  tier: 'free' | 'personal' | 'professional' | 'business' | 'agency';
  maxDomains: number;
  maxTenants: number;
  apiAccess: boolean;
  issuedAt: string;
  expiresAt: string;
  status: 'active' | 'expired' | 'cancelled' | 'suspended';
  boundInstanceId?: string;
  boundAt?: string;
  stripeSubscriptionId?: string;
  stripeSubscriptionItemId?: string;
  key?: string; // Only returned on download
}

export interface LicenseStatus {
  valid: boolean;
  status: string;
  expiresAt: string;
  daysRemaining: number;
  tier: string;
  maxDomains: number;
  maxTenants: number;
  apiAccess: boolean;
}

export interface CheckoutSession {
  id: string;
  url: string;
  status?: string;
}

export interface PortalSession {
  url: string;
}

export interface DevOverview {
  totalCustomers: number;
  totalLicenses: number;
  activeLicenses: number;
  totalRevenue: number;
  monthlyRevenue: number;
  recentCustomers: Customer[];
  recentLicenses: License[];
}

export interface DevAnalytics {
  period: string;
  totalRequests: number;
  totalDomains: number;
  totalBandwidth: number;
  byTier: Record<string, number>;
  timeSeries: Array<{
    timestamp: string;
    requests: number;
    domains: number;
  }>;
}

export interface AttackStats {
  totalBlocked: number;
  last24h: number;
  last7d: number;
  last30d: number;
  byType: Record<string, number>;
}

export interface AttackMapFlow {
  sourceCountry: string;
  sourceCity?: string;
  targetCountry: string;
  targetCity?: string;
  count: number;
  lat?: number;
  lon?: number;
}

export interface AttackSummary {
  total: number;
  byType: Record<string, number>;
  byCountry: Record<string, number>;
  topSources: Array<{ ip: string; count: number; country?: string }>;
}

export interface AttackTimeline {
  data: Array<{
    timestamp: string;
    count: number;
    byType: Record<string, number>;
  }>;
}

export interface GeoIpSettings {
  accountId: string;
  licenseKeyMasked: string;
  lastUpdated?: string;
}

export interface GeoIpStatus {
  configured: boolean;
  countryDbVersion?: string;
  asnDbVersion?: string;
  lastDownload?: string;
  entryCount?: number;
}

export interface GeoIpLookup {
  ip: string;
  country?: string;
  countryCode?: string;
  city?: string;
  asn?: number;
  asnOrg?: string;
}

export interface PhoneHomeReport {
  licenseId: string;
  instanceId: string;
  version: string;
  domains: number;
  tenants: number;
  requests24h: number;
  bytesIn24h: number;
  bytesOut24h: number;
  attacks24h?: number;
  uptime?: number;
}

export interface VersionInfo {
  version: string;
  releaseNotesUrl?: string;
  dockerImage?: string;
  publishedAt?: string;
}

export interface StripeConfig {
  publishableKey: string;
}

export interface EarlyAccessSignup {
  email: string;
  name?: string;
  company?: string;
  useCase?: string;
}

// ============================================================================
// YaimboApiClient
// ============================================================================

export class YaimboApiClient {
  private context: APIRequestContext | null = null;
  private token: string | null = null;
  private licenseKey: string | null = null;

  constructor(private baseUrl: string = process.env.YAIMBO_WEB_URL || 'http://localhost:8090') {}

  /**
   * Initialize the API request context
   */
  async init(): Promise<void> {
    this.context = await request.newContext({
      baseURL: this.baseUrl,
      extraHTTPHeaders: {
        'Content-Type': 'application/json',
      },
    });
  }

  /**
   * Clean up the API request context
   */
  async dispose(): Promise<void> {
    if (this.context) {
      await this.context.dispose();
      this.context = null;
    }
  }

  /**
   * Set JWT token for authenticated requests
   */
  setToken(token: string): void {
    this.token = token;
  }

  /**
   * Clear JWT token
   */
  clearToken(): void {
    this.token = null;
  }

  /**
   * Set license key for license-authenticated requests
   */
  setLicenseKey(key: string): void {
    this.licenseKey = key;
  }

  /**
   * Get authorization headers
   */
  private getAuthHeaders(): Record<string, string> {
    const headers: Record<string, string> = {};
    if (this.token) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }
    return headers;
  }

  /**
   * Make a GET request
   */
  private async get<T>(path: string, options?: { params?: Record<string, string> }): Promise<T> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    let url = path;
    if (options?.params) {
      const searchParams = new URLSearchParams(options.params);
      url = `${path}?${searchParams.toString()}`;
    }

    const response = await this.context.get(url, {
      headers: this.getAuthHeaders(),
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`GET ${path} failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  /**
   * Make a POST request
   */
  private async post<T>(path: string, data?: unknown): Promise<T> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    const response = await this.context.post(path, {
      headers: this.getAuthHeaders(),
      data,
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`POST ${path} failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  /**
   * Make a PUT request
   */
  private async put<T>(path: string, data?: unknown): Promise<T> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    const response = await this.context.put(path, {
      headers: this.getAuthHeaders(),
      data,
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`PUT ${path} failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  /**
   * Make a DELETE request
   */
  private async delete<T>(path: string): Promise<T> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    const response = await this.context.delete(path, {
      headers: this.getAuthHeaders(),
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`DELETE ${path} failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  // ==========================================================================
  // Health & Status Endpoints (Public)
  // ==========================================================================

  /**
   * Simple health check
   */
  async health(): Promise<string> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');
    const response = await this.context.get('/health');
    return response.text();
  }

  /**
   * Get API status with version info
   */
  async status(): Promise<{ status: string; version: string; database: boolean }> {
    return this.get('/api/status');
  }

  /**
   * Get latest version for update checking
   */
  async getVersion(): Promise<VersionInfo> {
    return this.get('/api/version');
  }

  /**
   * Get Ed25519 public key for license verification
   */
  async getPublicKey(): Promise<{ publicKey: string }> {
    return this.get('/api/public-key');
  }

  // ==========================================================================
  // Authentication Endpoints
  // ==========================================================================

  /**
   * Register a new customer account
   */
  async register(email: string, password: string): Promise<AuthResponse> {
    return this.post('/api/auth/register', { email, password });
  }

  /**
   * Login with email and password
   */
  async login(email: string, password: string): Promise<AuthResponse> {
    const response = await this.post<AuthResponse>('/api/auth/login', { email, password });
    if (response.token) {
      this.setToken(response.token);
    }
    return response;
  }

  /**
   * Verify email with token
   */
  async verifyEmail(token: string): Promise<{ success: boolean }> {
    return this.post('/api/auth/verify-email', { token });
  }

  /**
   * Resend verification email
   */
  async resendVerification(email: string): Promise<{ success: boolean }> {
    return this.post('/api/auth/resend-verification', { email });
  }

  /**
   * Check email verification status
   */
  async checkVerification(email: string): Promise<{ verified: boolean }> {
    return this.post('/api/auth/check-verification', { email });
  }

  /**
   * Register from fh-admin instance
   */
  async instanceRegister(email: string, password: string, instanceId: string): Promise<AuthResponse> {
    return this.post('/api/auth/instance-register', { email, password, instance_id: instanceId });
  }

  /**
   * Login from fh-admin instance
   */
  async instanceLogin(email: string, password: string, instanceId: string): Promise<AuthResponse> {
    const response = await this.post<AuthResponse>('/api/auth/instance-login', {
      email,
      password,
      instance_id: instanceId,
    });
    if (response.token) {
      this.setToken(response.token);
    }
    return response;
  }

  /**
   * Refresh JWT token from instance
   */
  async instanceRefresh(refreshToken: string, instanceId: string): Promise<AuthResponse> {
    const response = await this.post<AuthResponse>('/api/auth/instance-refresh', {
      refresh_token: refreshToken,
      instance_id: instanceId,
    });
    if (response.token) {
      this.setToken(response.token);
    }
    return response;
  }

  /**
   * Get current authenticated user info
   */
  async me(): Promise<Customer> {
    return this.get('/api/auth/me');
  }

  /**
   * Delete current user account
   */
  async deleteAccount(): Promise<{ success: boolean }> {
    return this.delete('/api/auth/me');
  }

  /**
   * Refresh authentication token
   */
  async refresh(): Promise<AuthResponse> {
    const response = await this.post<AuthResponse>('/api/auth/refresh');
    if (response.token) {
      this.setToken(response.token);
    }
    return response;
  }

  // ==========================================================================
  // Customer Lookup Endpoints
  // ==========================================================================

  /**
   * Look up customer by email (for fh-admin access list)
   */
  async lookupCustomer(email: string): Promise<Customer | null> {
    return this.get('/api/customers/lookup', { params: { email } });
  }

  // ==========================================================================
  // License Endpoints
  // ==========================================================================

  /**
   * Verify license key (offline, public)
   */
  async verifyLicense(licenseKey: string): Promise<LicenseStatus> {
    return this.post('/api/licenses/verify', { license_key: licenseKey });
  }

  /**
   * Download license key by ID
   */
  async downloadLicense(licenseId: string): Promise<License> {
    return this.get(`/api/licenses/${licenseId}/download`);
  }

  /**
   * Check license status and expiry
   */
  async getLicenseStatus(licenseId: string): Promise<LicenseStatus> {
    return this.get(`/api/licenses/${licenseId}/status`);
  }

  /**
   * Activate/bind license to instance
   */
  async activateLicense(licenseId: string, instanceId: string): Promise<License> {
    return this.post(`/api/licenses/${licenseId}/activate`, { instance_id: instanceId });
  }

  /**
   * Release instance binding
   */
  async releaseLicense(licenseId: string): Promise<License> {
    return this.post(`/api/licenses/${licenseId}/release`);
  }

  /**
   * Find licenses for authenticated customer
   */
  async lookupLicenses(): Promise<License[]> {
    return this.post('/api/licenses/lookup');
  }

  /**
   * Upgrade license to higher tier
   */
  async upgradeLicense(licenseId: string, targetTier: string): Promise<License> {
    return this.post(`/api/licenses/${licenseId}/upgrade`, { tier: targetTier });
  }

  /**
   * Downgrade license to lower tier
   */
  async downgradeLicense(licenseId: string, targetTier: string): Promise<License> {
    return this.post(`/api/licenses/${licenseId}/downgrade`, { tier: targetTier });
  }

  /**
   * Cancel license subscription
   */
  async cancelLicense(licenseId: string): Promise<License> {
    return this.post(`/api/licenses/${licenseId}/cancel`);
  }

  // ==========================================================================
  // Stripe & Checkout Endpoints
  // ==========================================================================

  /**
   * Get Stripe publishable key
   */
  async getStripeConfig(): Promise<StripeConfig> {
    return this.get('/api/stripe/config');
  }

  /**
   * Create Stripe checkout session
   */
  async createCheckoutSession(tier: string, billingPeriod: 'monthly' | 'yearly'): Promise<CheckoutSession> {
    return this.post('/api/stripe/checkout', { tier, billingPeriod });
  }

  /**
   * Get checkout session status
   */
  async getCheckoutSession(sessionId: string): Promise<CheckoutSession> {
    return this.get(`/api/stripe/checkout/${sessionId}`);
  }

  /**
   * Create billing portal session
   */
  async createPortalSession(): Promise<PortalSession> {
    return this.post('/api/stripe/portal');
  }

  // ==========================================================================
  // Developer Dashboard Endpoints
  // ==========================================================================

  /**
   * Get dashboard overview stats
   */
  async devOverview(): Promise<DevOverview> {
    return this.get('/api/dev/overview');
  }

  /**
   * List all licenses (searchable)
   */
  async devListLicenses(params?: {
    search?: string;
    status?: string;
    tier?: string;
    page?: number;
    limit?: number;
  }): Promise<{ licenses: License[]; total: number }> {
    const queryParams: Record<string, string> = {};
    if (params?.search) queryParams.search = params.search;
    if (params?.status) queryParams.status = params.status;
    if (params?.tier) queryParams.tier = params.tier;
    if (params?.page) queryParams.page = params.page.toString();
    if (params?.limit) queryParams.limit = params.limit.toString();
    return this.get('/api/dev/licenses', { params: queryParams });
  }

  /**
   * Get license details with analytics
   */
  async devGetLicense(licenseId: string): Promise<License & { analytics?: DevAnalytics }> {
    return this.get(`/api/dev/licenses/${licenseId}`);
  }

  /**
   * Generate new license manually
   */
  async devCreateLicense(data: {
    customerId: string;
    tier: string;
    maxDomains: number;
    maxTenants?: number;
    expiresAt?: string;
  }): Promise<License> {
    return this.post('/api/dev/licenses', data);
  }

  /**
   * Update license tier/limits
   */
  async devUpdateLicense(
    licenseId: string,
    data: {
      tier?: string;
      maxDomains?: number;
      maxTenants?: number;
      expiresAt?: string;
    }
  ): Promise<License> {
    return this.put(`/api/dev/licenses/${licenseId}`, data);
  }

  /**
   * Revoke license
   */
  async devDeleteLicense(licenseId: string): Promise<{ success: boolean }> {
    return this.delete(`/api/dev/licenses/${licenseId}`);
  }

  /**
   * Force release instance binding
   */
  async devReleaseLicense(licenseId: string): Promise<License> {
    return this.post(`/api/dev/licenses/${licenseId}/release`);
  }

  /**
   * List all customers (paginated)
   */
  async devListCustomers(params?: {
    search?: string;
    page?: number;
    limit?: number;
  }): Promise<{ customers: Customer[]; total: number }> {
    const queryParams: Record<string, string> = {};
    if (params?.search) queryParams.search = params.search;
    if (params?.page) queryParams.page = params.page.toString();
    if (params?.limit) queryParams.limit = params.limit.toString();
    return this.get('/api/dev/customers', { params: queryParams });
  }

  /**
   * Get customer details with licenses
   */
  async devGetCustomer(customerId: string): Promise<Customer & { licenses: License[] }> {
    return this.get(`/api/dev/customers/${customerId}`);
  }

  /**
   * Get detailed analytics (time-series)
   */
  async devGetAnalytics(params?: {
    startDate?: string;
    endDate?: string;
    granularity?: 'hour' | 'day' | 'week' | 'month';
  }): Promise<DevAnalytics> {
    const queryParams: Record<string, string> = {};
    if (params?.startDate) queryParams.startDate = params.startDate;
    if (params?.endDate) queryParams.endDate = params.endDate;
    if (params?.granularity) queryParams.granularity = params.granularity;
    return this.get('/api/dev/analytics', { params: queryParams });
  }

  /**
   * Get per-license analytics
   */
  async devGetLicenseAnalytics(licenseId: string): Promise<DevAnalytics> {
    return this.get(`/api/dev/analytics/${licenseId}`);
  }

  // ==========================================================================
  // GeoIP Management Endpoints (Developer)
  // ==========================================================================

  /**
   * Get MaxMind credentials (masked)
   */
  async getGeoIpSettings(): Promise<GeoIpSettings> {
    return this.get('/api/geoip/settings');
  }

  /**
   * Update MaxMind credentials
   */
  async updateGeoIpSettings(accountId: string, licenseKey: string): Promise<GeoIpSettings> {
    return this.put('/api/geoip/settings', { accountId, licenseKey });
  }

  /**
   * Get GeoIP database status
   */
  async getGeoIpStatus(): Promise<GeoIpStatus> {
    return this.get('/api/geoip/status');
  }

  /**
   * Download GeoIP database from MaxMind
   */
  async downloadGeoIpDatabase(): Promise<{ success: boolean; message?: string }> {
    return this.post('/api/geoip/download');
  }

  /**
   * Test IP geolocation lookup
   */
  async geoIpLookup(ip: string): Promise<GeoIpLookup> {
    return this.get(`/api/geoip/lookup/${ip}`);
  }

  // ==========================================================================
  // Phone-Home / Usage Reporting Endpoints
  // ==========================================================================

  /**
   * Send usage report from fh-admin instance
   */
  async phoneHome(report: PhoneHomeReport): Promise<{ success: boolean }> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    const response = await this.context.post('/api/phone-home', {
      data: report,
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`POST /api/phone-home failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  /**
   * Get phone-home status
   */
  async getPhoneHomeStatus(licenseKey: string): Promise<{ lastReport?: string; enabled: boolean }> {
    if (!this.context) throw new Error('Client not initialized. Call init() first.');

    const response = await this.context.get('/api/phone-home/status', {
      headers: { 'X-License-Key': licenseKey },
    });

    if (!response.ok()) {
      const error = await response.text();
      throw new Error(`GET /api/phone-home/status failed: ${response.status()} - ${error}`);
    }

    return response.json();
  }

  // ==========================================================================
  // Instance Email Relay Endpoints
  // ==========================================================================

  /**
   * Send email via relay (for fh-admin instances)
   */
  async sendEmail(
    instanceId: string,
    emailType:
      | 'tenant_invitation'
      | 'license_expiry_warning'
      | 'license_expired'
      | 'password_reset'
      | 'billing_invoice'
      | 'ai_alert',
    data: Record<string, unknown>
  ): Promise<{ success: boolean; messageId?: string }> {
    return this.post(`/api/instances/${instanceId}/email/send`, {
      type: emailType,
      ...data,
    });
  }

  // ==========================================================================
  // Attack Dashboard Endpoints (Public)
  // ==========================================================================

  /**
   * Get aggregated attack flows for public map
   */
  async getPublicAttackMap(
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<{ flows: AttackMapFlow[] }> {
    return this.get('/api/public/attacks/map', { params: { timeRange } });
  }

  /**
   * Get high-level attack stats for marketing
   */
  async getPublicAttackStats(): Promise<AttackStats> {
    return this.get('/api/public/attacks/stats');
  }

  // ==========================================================================
  // Attack Dashboard Endpoints (Developer)
  // ==========================================================================

  /**
   * Get global attack totals with breakdown
   */
  async devGetAttackSummary(
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<AttackSummary> {
    return this.get('/api/dev/attacks/summary', { params: { timeRange } });
  }

  /**
   * Get detailed attack flows with attribution
   */
  async devGetAttackMap(
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<{ flows: AttackMapFlow[] }> {
    return this.get('/api/dev/attacks/map', { params: { timeRange } });
  }

  /**
   * Get hourly attack counts for charts
   */
  async devGetAttackTimeline(
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<AttackTimeline> {
    return this.get('/api/dev/attacks/timeline', { params: { timeRange } });
  }

  /**
   * Get origin→destination flows visualization
   */
  async devGetAttackFlows(
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<{ flows: AttackMapFlow[] }> {
    return this.get('/api/dev/attacks/flows', { params: { timeRange } });
  }

  /**
   * Get per-license attack drill-down
   */
  async devGetLicenseAttacks(
    licenseId: string,
    timeRange: '1h' | '6h' | '24h' | '7d' | '30d' = '24h'
  ): Promise<AttackSummary> {
    return this.get(`/api/dev/attacks/license/${licenseId}`, { params: { timeRange } });
  }

  // ==========================================================================
  // Early Access Endpoints
  // ==========================================================================

  /**
   * Sign up for early access waitlist
   */
  async signUpEarlyAccess(data: EarlyAccessSignup): Promise<{ success: boolean }> {
    return this.post('/api/early-access/signup', data);
  }
}
