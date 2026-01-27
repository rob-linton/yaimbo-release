/**
 * Type-safe API client for fh-admin REST endpoints.
 * Provides methods for all API operations with proper TypeScript types.
 */

// ============================================================================
// Type Definitions
// ============================================================================

export interface AuthResponse {
  token: string;
  is_super_admin: boolean;
  tenant_id?: string;
  email?: string;
  username?: string;
  role?: string;
  license_tier?: string;
}

export interface SessionResponse {
  tenant_id?: string;
  is_super_admin: boolean;
  role?: string;
  expires_at?: number;
  license?: {
    status: string;
    can_write: boolean;
    tier: string;
  };
}

export interface SetupStatus {
  initialized: boolean;
  has_password: boolean;
  needs_setup: boolean;
  account_linked: boolean;
  account_email?: string;
}

export interface ApiStatus {
  status: string;
  version: string;
  redis: boolean;
}

export interface Tenant {
  id: string;
  enabled: boolean;
  status: 'active' | 'suspended' | 'pending' | 'archived';
  created_at: number;
  updated_at?: number;
  metadata?: Record<string, string>;
  quota?: TenantQuota;
}

export interface TenantQuota {
  max_routes: number;
  max_domains: number;
  max_apikeys: number;
  max_rps: number;
  max_bandwidth: number;
}

export interface Domain {
  domain: string;
  tenant_id: string;
  verified: boolean;
  verified_at?: number;
  tls_mode?: 'off' | 'acme' | 'custom';
  tls_status?: 'pending' | 'active' | 'expired' | 'error';
}

export interface Route {
  id: string;
  host: string;
  path_prefix: string;
  upstream?: string;
  upstreams?: Array<{ url: string; weight: number }>;
  priority: number;
  enabled: boolean;
  health_check_path?: string;
  health_check_interval?: number;
}

export interface RouteHealth {
  route_id: string;
  overall_status: 'healthy' | 'degraded' | 'unhealthy';
  upstreams: Array<{
    url: string;
    status: 'healthy' | 'suspected' | 'dead';
    consecutive_failures: number;
  }>;
}

export interface User {
  id: string;
  username: string;
  role: 'admin' | 'operator';
  enabled: boolean;
  created_at: number;
  last_login?: number;
}

export interface ApiKey {
  id: string;
  name: string;
  created_at: number;
  last_used_at?: number;
  key?: string; // Only returned on creation
}

export interface MetricsSummary {
  requests: number;
  errors: number;
  bytes_in: number;
  bytes_out: number;
  avg_latency_ms: number;
  connections: number;
  websockets: number;
  status_1xx: number;
  status_2xx: number;
  status_3xx: number;
  status_4xx: number;
  status_5xx: number;
}

export interface CrsConfig {
  enabled: boolean;
  mode: 'off' | 'warn' | 'block';
  paranoia_level: number;
  anomaly_threshold: number;
  performance_tier: 'essential' | 'balanced' | 'comprehensive';
  categories: string[];
  exclusions: string[];
  inclusions: string[];
}

export interface DosConfig {
  enabled: boolean;
  mode: 'off' | 'warn' | 'throttle' | 'block';
  ip_burst_limit: number;
  ip_sustained_limit: number;
  tenant_limit: number;
  auto_block_threshold: number;
  auto_block_duration_secs: number;
}

export interface BotProtectionConfig {
  categories: string[];
  whitelist: string[];
  auto_block: {
    mode: 'off' | 'warn' | 'block';
    threshold: number;
    duration_hours: number;
  };
}

export interface TrustConfig {
  enabled: boolean;
  level_0_adjustment: number;
  level_1_adjustment: number;
  level_2_adjustment: number;
  level_3_adjustment: number;
  promote_threshold: number;
  recovery_cooldown_secs: number;
}

export interface License {
  status: 'active' | 'expired' | 'expiredNoGrace' | 'exceeded' | 'unlicensed' | 'released';
  tier: 'free' | 'personal' | 'professional' | 'business' | 'agency';
  max_domains: number;
  max_tenants: number;
  api_access: boolean;
  expires_at?: number;
  customer?: string;
  email?: string;
}

export interface Notification {
  id: string;
  type: string;
  message: string;
  tenant_id?: string;
  created_at: number;
  read: boolean;
}

export interface ApiError {
  error: string;
  message?: string;
  status: number;
}

// ============================================================================
// API Client
// ============================================================================

export class FhAdminApiClient {
  private baseUrl: string;
  private token: string | null = null;
  private apiKey: string | null = null;

  constructor(baseUrl: string = process.env.FH_ADMIN_URL || 'http://localhost:8888') {
    this.baseUrl = baseUrl;
  }

  /**
   * Initialize the API client (no-op for fetch-based client)
   */
  async init(): Promise<void> {
    // No initialization needed for fetch-based client
  }

  /**
   * Dispose the API client (no-op for fetch-based client)
   */
  async dispose(): Promise<void> {
    this.clearAuth();
  }

  // --------------------------------------------------------------------------
  // Authentication
  // --------------------------------------------------------------------------

  setToken(token: string): void {
    this.token = token;
    this.apiKey = null;
  }

  setApiKey(apiKey: string): void {
    this.apiKey = apiKey;
    this.token = null;
  }

  clearAuth(): void {
    this.token = null;
    this.apiKey = null;
  }

  /**
   * Check if the client has valid authentication credentials
   */
  isAuthenticated(): boolean {
    return this.token !== null || this.apiKey !== null;
  }

  private getAuthHeaders(): Record<string, string> {
    if (this.token) {
      return { Authorization: `Bearer ${this.token}` };
    }
    if (this.apiKey) {
      return { 'X-API-Key': this.apiKey };
    }
    return {};
  }

  private async request<T>(
    method: string,
    path: string,
    body?: unknown,
    requireAuth: boolean = true
  ): Promise<T> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...(requireAuth ? this.getAuthHeaders() : {}),
    };

    const response = await fetch(`${this.baseUrl}${path}`, {
      method,
      headers,
      body: body ? JSON.stringify(body) : undefined,
    });

    if (!response.ok) {
      const errorBody = await response.json().catch(() => ({}));
      const error: ApiError = {
        error: errorBody.error || 'unknown_error',
        message: errorBody.message || response.statusText,
        status: response.status,
      };
      throw error;
    }

    // Handle empty responses
    const text = await response.text();
    if (!text) {
      return {} as T;
    }
    return JSON.parse(text) as T;
  }

  // --------------------------------------------------------------------------
  // Health & Status (Public)
  // --------------------------------------------------------------------------

  async getStatus(): Promise<ApiStatus> {
    return this.request<ApiStatus>('GET', '/api/status', undefined, false);
  }

  async getSetupStatus(): Promise<SetupStatus> {
    return this.request<SetupStatus>('GET', '/api/setup/status', undefined, false);
  }

  // --------------------------------------------------------------------------
  // Authentication Endpoints
  // --------------------------------------------------------------------------

  async loginAsTenant(tenantId: string, password: string): Promise<AuthResponse> {
    const response = await this.request<AuthResponse>(
      'POST',
      '/api/auth/login',
      { tenant_id: tenantId, password },
      false
    );
    this.token = response.token;
    return response;
  }

  async loginAsSuperAdmin(email: string, password: string): Promise<AuthResponse> {
    const response = await this.request<AuthResponse>(
      'POST',
      '/api/auth/login',
      { email, password },
      false
    );
    this.token = response.token;
    return response;
  }

  async loginAsTeamMember(
    tenantId: string,
    username: string,
    password: string
  ): Promise<AuthResponse> {
    const response = await this.request<AuthResponse>(
      'POST',
      '/api/auth/login',
      { tenant_id: tenantId, username, password },
      false
    );
    this.token = response.token;
    return response;
  }

  async logout(): Promise<void> {
    await this.request<void>('POST', '/api/auth/logout');
    this.clearAuth();
  }

  async getSession(): Promise<SessionResponse> {
    return this.request<SessionResponse>('GET', '/api/auth/session');
  }

  async validateInviteToken(token: string): Promise<AuthResponse> {
    return this.request<AuthResponse>(
      'POST',
      '/api/auth/invite/validate',
      { token },
      false
    );
  }

  async setPassword(token: string, password: string): Promise<void> {
    // Use the invite token for auth
    this.token = token;
    await this.request<void>('POST', '/api/auth/set-password', { password });
  }

  // --------------------------------------------------------------------------
  // Tenant Management
  // --------------------------------------------------------------------------

  async listTenants(): Promise<string[]> {
    const response = await this.request<{ tenants: string[] }>('GET', '/api/tenants');
    return response.tenants;
  }

  async createTenant(data: {
    id: string;
    password?: string;
    metadata?: Record<string, string>;
    quota_preset?: number;
  }): Promise<Tenant> {
    return this.request<Tenant>('POST', '/api/tenants', data);
  }

  async getTenant(id: string): Promise<Tenant> {
    return this.request<Tenant>('GET', `/api/tenants/${id}`);
  }

  async updateTenant(id: string, data: Partial<Tenant>): Promise<Tenant> {
    return this.request<Tenant>('PUT', `/api/tenants/${id}`, data);
  }

  async deleteTenant(id: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${id}`);
  }

  async updateTenantPassword(id: string, password: string): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${id}/password`, { password });
  }

  async updateTenantStatus(
    id: string,
    status: 'active' | 'suspended' | 'pending' | 'archived'
  ): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${id}/status`, { status });
  }

  async setTenantEnabled(id: string, enabled: boolean): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${id}/enabled`, { enabled });
  }

  async getTenantProfile(id: string): Promise<{ email?: string }> {
    return this.request<{ email?: string }>('GET', `/api/tenants/${id}/profile`);
  }

  async updateTenantProfile(id: string, email: string): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${id}/profile`, { email });
  }

  async changeTenantPassword(
    id: string,
    currentPassword: string,
    newPassword: string
  ): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${id}/password/change`, {
      current_password: currentPassword,
      new_password: newPassword,
    });
  }

  // --------------------------------------------------------------------------
  // Tenant Invitations
  // --------------------------------------------------------------------------

  async sendTenantInvite(id: string, email: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${id}/invite`, { email });
  }

  async getTenantInviteStatus(id: string): Promise<{
    sent_at?: number;
    verified_at?: number;
    password_set?: boolean;
  }> {
    return this.request('GET', `/api/tenants/${id}/invite/status`);
  }

  // --------------------------------------------------------------------------
  // Domain Management
  // --------------------------------------------------------------------------

  async listDomains(tenantId?: string): Promise<Domain[]> {
    const query = tenantId ? `?tenant_id=${tenantId}` : '';
    const response = await this.request<{ domains: Domain[] }>('GET', `/api/domains${query}`);
    return response.domains;
  }

  async createDomain(domain: string, tenantId: string): Promise<Domain> {
    return this.request<Domain>('POST', '/api/domains', { domain, tenant_id: tenantId });
  }

  async getDomain(domain: string): Promise<Domain> {
    return this.request<Domain>('GET', `/api/domains/${encodeURIComponent(domain)}`);
  }

  async deleteDomain(domain: string): Promise<void> {
    await this.request<void>('DELETE', `/api/domains/${encodeURIComponent(domain)}`);
  }

  async initiateDomainVerification(domain: string): Promise<{
    domain: string;
    verification_token: string;
    cname_record: string;
    cname_target: string;
    instructions: string;
  }> {
    return this.request('POST', `/api/domains/${encodeURIComponent(domain)}/verify`);
  }

  async getDomainVerificationStatus(domain: string): Promise<{ verified: boolean; verified_at?: number }> {
    return this.request('GET', `/api/domains/${encodeURIComponent(domain)}/verify/status`);
  }

  async transferDomain(domain: string, toTenantId: string): Promise<void> {
    await this.request<void>('POST', `/api/domains/${encodeURIComponent(domain)}/transfer`, {
      tenant_id: toTenantId,
    });
  }

  // --------------------------------------------------------------------------
  // DNS
  // --------------------------------------------------------------------------

  async getServerIp(): Promise<{ server_ip: string; message: string }> {
    return this.request('GET', '/api/dns/server-ip');
  }

  async checkDomainDns(domain: string): Promise<{
    dns_configured: boolean;
    resolved_ips: string[];
    expected_ip?: string;
  }> {
    return this.request('GET', `/api/domains/${encodeURIComponent(domain)}/dns/check`);
  }

  async getDnsInstructions(domain: string): Promise<{ instructions: string }> {
    return this.request('GET', `/api/domains/${encodeURIComponent(domain)}/dns/instructions`);
  }

  // --------------------------------------------------------------------------
  // TLS / Certificate Management
  // --------------------------------------------------------------------------

  async getDomainTls(domain: string): Promise<{
    mode: 'off' | 'acme' | 'custom';
    status?: string;
    expires_at?: number;
    issuer?: string;
  }> {
    return this.request('GET', `/api/domains/${encodeURIComponent(domain)}/tls`);
  }

  async setDomainTlsMode(domain: string, mode: 'off' | 'acme' | 'custom'): Promise<void> {
    await this.request<void>('PUT', `/api/domains/${encodeURIComponent(domain)}/tls`, { mode });
  }

  async deleteDomainTls(domain: string): Promise<void> {
    await this.request<void>('DELETE', `/api/domains/${encodeURIComponent(domain)}/tls`);
  }

  async uploadDomainCertificate(
    domain: string,
    cert: string,
    key: string,
    chain?: string
  ): Promise<void> {
    await this.request<void>('POST', `/api/domains/${encodeURIComponent(domain)}/tls/upload`, {
      cert,
      key,
      chain,
    });
  }

  async requestAcmeCertificate(domain: string, email: string): Promise<void> {
    await this.request<void>('POST', `/api/domains/${encodeURIComponent(domain)}/tls/acme`, {
      email,
    });
  }

  async getDomainTlsStatus(domain: string): Promise<{ status: string; error?: string }> {
    return this.request('GET', `/api/domains/${encodeURIComponent(domain)}/tls/status`);
  }

  async renewDomainCertificate(domain: string): Promise<void> {
    await this.request<void>('POST', `/api/domains/${encodeURIComponent(domain)}/tls/renew`);
  }

  async getTlsSummary(): Promise<{
    total: number;
    active: number;
    pending: number;
    expired: number;
  }> {
    return this.request('GET', '/api/tls/summary');
  }

  // --------------------------------------------------------------------------
  // Route Management
  // --------------------------------------------------------------------------

  async listRoutes(tenantId: string): Promise<Route[]> {
    const response = await this.request<{ routes: Route[] }>(
      'GET',
      `/api/tenants/${tenantId}/routes`
    );
    return response.routes;
  }

  async createRoute(tenantId: string, route: Omit<Route, 'id'>): Promise<Route> {
    const response = await this.request<{ created: boolean; route: Route }>(
      'POST',
      `/api/tenants/${tenantId}/routes`,
      route
    );
    return response.route;
  }

  async getRoute(tenantId: string, routeId: string): Promise<Route> {
    const response = await this.request<{ route: Route }>(
      'GET',
      `/api/tenants/${tenantId}/routes/${routeId}`
    );
    return response.route;
  }

  async updateRoute(tenantId: string, routeId: string, route: Partial<Route>): Promise<Route> {
    const response = await this.request<{ route: Route; updated: boolean }>(
      'PUT',
      `/api/tenants/${tenantId}/routes/${routeId}`,
      route
    );
    return response.route;
  }

  async deleteRoute(tenantId: string, routeId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/routes/${routeId}`);
  }

  async getRoutesHealth(tenantId: string): Promise<RouteHealth[]> {
    const response = await this.request<{ health: RouteHealth[] }>(
      'GET',
      `/api/tenants/${tenantId}/routes/health`
    );
    return response.health;
  }

  async getRouteHealth(tenantId: string, routeId: string): Promise<RouteHealth> {
    return this.request<RouteHealth>(
      'GET',
      `/api/tenants/${tenantId}/routes/${routeId}/health`
    );
  }

  async reorderRoutes(tenantId: string, routeIds: string[]): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/routes/reorder`, {
      order: routeIds,
    });
  }

  // --------------------------------------------------------------------------
  // Configuration
  // --------------------------------------------------------------------------

  async getGlobalDefaults(): Promise<Record<string, string>> {
    const response = await this.request<{ defaults: Record<string, string> }>(
      'GET',
      '/api/config/defaults'
    );
    return response.defaults;
  }

  async updateGlobalDefaults(config: Record<string, unknown>): Promise<void> {
    await this.request<void>('PUT', '/api/config/defaults', config);
  }

  async getGlobalDosDefaults(): Promise<Record<string, string>> {
    const response = await this.request<{ defaults: Record<string, string> }>(
      'GET',
      '/api/config/dos-defaults'
    );
    return response.defaults;
  }

  async updateGlobalDosDefaults(config: Partial<DosConfig>): Promise<void> {
    await this.request<void>('PUT', '/api/config/dos-defaults', config);
  }

  async getQuotaPresets(): Promise<Record<string, TenantQuota>> {
    return this.request('GET', '/api/config/quota-presets');
  }

  async updateQuotaPresets(presets: Record<string, TenantQuota>): Promise<void> {
    await this.request<void>('PUT', '/api/config/quota-presets', presets);
  }

  async getTenantConfig(tenantId: string): Promise<Record<string, string>> {
    const response = await this.request<{ config: Record<string, string> }>(
      'GET',
      `/api/tenants/${tenantId}/config`
    );
    return response.config;
  }

  async updateTenantConfig(tenantId: string, config: Record<string, unknown>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/config`, config);
  }

  async getTenantQuota(tenantId: string): Promise<TenantQuota> {
    return this.request('GET', `/api/tenants/${tenantId}/quota`);
  }

  async updateTenantQuota(tenantId: string, quota: Partial<TenantQuota>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/quota`, quota);
  }

  async getTenantMetadata(tenantId: string): Promise<Record<string, string>> {
    const response = await this.request<{ metadata: Record<string, string> }>(
      'GET',
      `/api/tenants/${tenantId}/metadata`
    );
    return response.metadata;
  }

  async updateTenantMetadata(tenantId: string, metadata: Record<string, string>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/metadata`, metadata);
  }

  // --------------------------------------------------------------------------
  // User Management
  // --------------------------------------------------------------------------

  async listUsers(tenantId: string): Promise<User[]> {
    const response = await this.request<{ users: User[] }>(
      'GET',
      `/api/tenants/${tenantId}/users`
    );
    return response.users;
  }

  async createUser(
    tenantId: string,
    data: { username: string; password: string; role: 'admin' | 'operator' }
  ): Promise<User> {
    return this.request<User>('POST', `/api/tenants/${tenantId}/users`, data);
  }

  async getUser(tenantId: string, userId: string): Promise<User> {
    return this.request<User>('GET', `/api/tenants/${tenantId}/users/${userId}`);
  }

  async updateUser(tenantId: string, userId: string, data: Partial<User>): Promise<User> {
    return this.request<User>('PUT', `/api/tenants/${tenantId}/users/${userId}`, data);
  }

  async deleteUser(tenantId: string, userId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/users/${userId}`);
  }

  async updateUserPassword(tenantId: string, userId: string, password: string): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/users/${userId}/password`, {
      password,
    });
  }

  async setUserEnabled(tenantId: string, userId: string, enabled: boolean): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/users/${userId}/enabled`, {
      enabled,
    });
  }

  // --------------------------------------------------------------------------
  // API Keys
  // --------------------------------------------------------------------------

  async listApiKeys(tenantId: string): Promise<ApiKey[]> {
    const response = await this.request<{ apikeys: ApiKey[] }>(
      'GET',
      `/api/tenants/${tenantId}/apikeys`
    );
    return response.apikeys;
  }

  async createApiKey(tenantId: string, name: string): Promise<ApiKey> {
    return this.request<ApiKey>('POST', `/api/tenants/${tenantId}/apikeys`, { name });
  }

  async revokeApiKey(tenantId: string, keyId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/apikeys/${keyId}`);
  }

  async listAdminApiKeys(): Promise<ApiKey[]> {
    const response = await this.request<{ apikeys: ApiKey[] }>('GET', '/api/admin/apikeys');
    return response.apikeys;
  }

  async createAdminApiKey(name: string): Promise<ApiKey> {
    return this.request<ApiKey>('POST', '/api/admin/apikeys', { name });
  }

  async revokeAdminApiKey(keyId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/admin/apikeys/${keyId}`);
  }

  // --------------------------------------------------------------------------
  // Admin Profile
  // --------------------------------------------------------------------------

  async getAdminProfile(): Promise<{ email: string }> {
    return this.request<{ email: string }>('GET', '/api/admin/profile');
  }

  async updateAdminProfile(data: { email: string }): Promise<{ email: string }> {
    return this.request<{ email: string }>('PUT', '/api/admin/profile', data);
  }

  async changeAdminPassword(currentPassword: string, newPassword: string): Promise<void> {
    await this.request<void>('PUT', '/api/admin/password', {
      current_password: currentPassword,
      new_password: newPassword,
    });
  }

  // --------------------------------------------------------------------------
  // Instance Access List
  // --------------------------------------------------------------------------

  async listAccessUsers(): Promise<Array<{
    customer_id: string;
    email: string;
    added_at: string;
    added_by: string;
  }>> {
    const response = await this.request<{ users: unknown[] }>('GET', '/api/admin/access');
    return response.users as Array<{
      customer_id: string;
      email: string;
      added_at: string;
      added_by: string;
    }>;
  }

  async addAccessUser(customerId: string, email: string): Promise<void> {
    await this.request<void>('POST', '/api/admin/access', { customer_id: customerId, email });
  }

  async removeAccessUser(customerId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/admin/access/${customerId}`);
  }

  async lookupPortalUser(email: string): Promise<{ customer_id: string; email: string } | null> {
    try {
      return await this.request<{ customer_id: string; email: string }>(
        'GET',
        `/api/admin/access/lookup?email=${encodeURIComponent(email)}`
      );
    } catch {
      return null;
    }
  }

  // --------------------------------------------------------------------------
  // Metrics
  // --------------------------------------------------------------------------

  async getMetricsSummary(tenantId: string): Promise<MetricsSummary> {
    return this.request('GET', `/api/tenants/${tenantId}/metrics/summary`);
  }

  async getMetricsTimeseries(
    tenantId: string,
    metric: string,
    minutes?: number
  ): Promise<Array<{ timestamp: number; value: number }>> {
    const query = minutes ? `?minutes=${minutes}` : '';
    return this.request('GET', `/api/tenants/${tenantId}/metrics/timeseries/${metric}${query}`);
  }

  async getRouteMetrics(tenantId: string): Promise<Record<string, MetricsSummary>> {
    return this.request('GET', `/api/tenants/${tenantId}/metrics/routes`);
  }

  async getRecentErrors(tenantId: string): Promise<Array<{
    timestamp: number;
    message: string;
    route_id?: string;
    status_code?: number;
  }>> {
    const response = await this.request<{ errors: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/metrics/errors`
    );
    return response.errors as Array<{
      timestamp: number;
      message: string;
      route_id?: string;
      status_code?: number;
    }>;
  }

  async getConnectionProfiles(
    tenantId: string,
    options?: { limit?: number; offset?: number; sort?: string }
  ): Promise<{
    connections: Array<{ ip: string; requests: number; errors: number; blocked: boolean }>;
    total: number;
  }> {
    const params = new URLSearchParams();
    if (options?.limit) params.set('limit', String(options.limit));
    if (options?.offset) params.set('offset', String(options.offset));
    if (options?.sort) params.set('sort', options.sort);
    const query = params.toString() ? `?${params}` : '';
    return this.request('GET', `/api/tenants/${tenantId}/metrics/connections${query}`);
  }

  async resetMetrics(tenantId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/metrics`);
  }

  async getGlobalMetrics(): Promise<MetricsSummary> {
    return this.request('GET', '/api/metrics/global');
  }

  async getActiveInstances(): Promise<Array<{
    instance_id: string;
    connections: number;
    websockets: number;
    last_heartbeat: number;
  }>> {
    const response = await this.request<{ instances: unknown[] }>('GET', '/api/metrics/instances');
    return response.instances as Array<{
      instance_id: string;
      connections: number;
      websockets: number;
      last_heartbeat: number;
    }>;
  }

  // --------------------------------------------------------------------------
  // IP Blocking
  // --------------------------------------------------------------------------

  async getSessionBlockedIps(tenantId: string): Promise<string[]> {
    const response = await this.request<{ blocked: string[] }>(
      'GET',
      `/api/tenants/${tenantId}/connections/blocked`
    );
    return response.blocked;
  }

  async blockIp(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/connections/${ip}/block`);
  }

  async unblockIp(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/connections/${ip}/block`);
  }

  async getPermanentBlocks(tenantId: string): Promise<Array<{
    ip: string;
    reason: string;
    blocked_at: number;
    blocked_by: string;
  }>> {
    const response = await this.request<{ blocks: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/blocks/permanent`
    );
    return response.blocks as Array<{
      ip: string;
      reason: string;
      blocked_at: number;
      blocked_by: string;
    }>;
  }

  async addPermanentBlock(tenantId: string, ip: string, reason: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/blocks/permanent`, { ip, reason });
  }

  async removePermanentBlock(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/blocks/permanent/${ip}`);
  }

  // --------------------------------------------------------------------------
  // Whitelist
  // --------------------------------------------------------------------------

  async getWhitelist(tenantId: string): Promise<Array<{
    entry: string;
    note?: string;
    added_at: number;
    added_by: string;
  }>> {
    const response = await this.request<{ entries: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/whitelist`
    );
    return response.entries as Array<{
      entry: string;
      note?: string;
      added_at: number;
      added_by: string;
    }>;
  }

  async addWhitelistEntry(tenantId: string, entry: string, note?: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/whitelist`, { entry, note });
  }

  async removeWhitelistEntry(tenantId: string, entry: string): Promise<void> {
    await this.request<void>(
      'DELETE',
      `/api/tenants/${tenantId}/whitelist/${encodeURIComponent(entry)}`
    );
  }

  async updateWhitelistEntry(tenantId: string, entry: string, note: string): Promise<void> {
    await this.request<void>(
      'PUT',
      `/api/tenants/${tenantId}/whitelist/${encodeURIComponent(entry)}`,
      { note }
    );
  }

  // --------------------------------------------------------------------------
  // CRS / WAF
  // --------------------------------------------------------------------------

  async getCrsConfig(tenantId: string): Promise<CrsConfig> {
    return this.request('GET', `/api/tenants/${tenantId}/crs`);
  }

  async updateCrsConfig(tenantId: string, config: Partial<CrsConfig>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/crs`, config);
  }

  async getCrsCategory(tenantId: string, category: string): Promise<{
    enabled: boolean;
    rules: Array<{ id: string; description: string; excluded: boolean; included: boolean }>;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/crs/categories/${category}/rules`);
  }

  async updateCrsCategory(tenantId: string, category: string, enabled: boolean): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/crs/categories/${category}`, {
      enabled,
    });
  }

  async resetCrsCategory(tenantId: string, category: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/crs/categories/${category}/reset`);
  }

  async addCrsExclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/crs/exclusions`, {
      rule_id: ruleId,
    });
  }

  async removeCrsExclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/crs/exclusions/${ruleId}`);
  }

  async addCrsInclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/crs/inclusions`, {
      rule_id: ruleId,
    });
  }

  async removeCrsInclusion(tenantId: string, ruleId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/crs/inclusions/${ruleId}`);
  }

  async getCrsRecentBlocks(tenantId: string): Promise<Array<{
    timestamp: number;
    ip: string;
    rule_id: string;
    score: number;
    path: string;
  }>> {
    const response = await this.request<{ blocks: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/crs/recent-blocks`
    );
    return response.blocks as Array<{
      timestamp: number;
      ip: string;
      rule_id: string;
      score: number;
      path: string;
    }>;
  }

  async applyCrsPreset(tenantId: string, presetId: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/crs/preset`, {
      preset_id: presetId,
    });
  }

  async clearCrsPreset(tenantId: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/crs/preset`);
  }

  async testCrsRules(tenantId: string, request: {
    method: string;
    path: string;
    headers?: Record<string, string>;
    body?: string;
  }): Promise<{
    blocked: boolean;
    score: number;
    matched_rules: string[];
  }> {
    return this.request('POST', `/api/tenants/${tenantId}/crs/test`, request);
  }

  async getCrsSummary(tenantId: string): Promise<{
    total_blocked: number;
    total_warned: number;
    top_rules: Array<{ rule_id: string; count: number }>;
    top_ips: Array<{ ip: string; count: number }>;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/metrics/crs-summary`);
  }

  // --------------------------------------------------------------------------
  // DoS Protection
  // --------------------------------------------------------------------------

  async getDosConfig(tenantId: string): Promise<DosConfig> {
    return this.request('GET', `/api/tenants/${tenantId}/dos`);
  }

  async updateDosConfig(tenantId: string, config: Partial<DosConfig>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/dos`, config);
  }

  async getDosStatus(tenantId: string): Promise<{
    under_attack: boolean;
    attack_type?: string;
    current_rps: number;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/dos/status`);
  }

  async getDosBlocks(tenantId: string): Promise<Array<{
    ip: string;
    reason: string;
    blocked_at: number;
    expires_at: number;
  }>> {
    const response = await this.request<{ blocks: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/dos/blocks`
    );
    return response.blocks as Array<{
      ip: string;
      reason: string;
      blocked_at: number;
      expires_at: number;
    }>;
  }

  async addDosBlock(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/dos/blocks`, { ip });
  }

  async removeDosBlock(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('DELETE', `/api/tenants/${tenantId}/dos/blocks/${ip}`);
  }

  async resetDosCounters(tenantId: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/dos/reset-counters`);
  }

  async getDosAttacks(tenantId: string): Promise<Array<{
    timestamp: number;
    type: string;
    severity: string;
    duration_secs: number;
    blocked_requests: number;
  }>> {
    const response = await this.request<{ attacks: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/dos/attacks`
    );
    return response.attacks as Array<{
      timestamp: number;
      type: string;
      severity: string;
      duration_secs: number;
      blocked_requests: number;
    }>;
  }

  async getDosSummary(tenantId: string): Promise<{
    blocked_count: number;
    throttled_count: number;
    top_offenders: Array<{ ip: string; count: number }>;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/metrics/dos-summary`);
  }

  // --------------------------------------------------------------------------
  // Bot Protection
  // --------------------------------------------------------------------------

  async getBotProtection(tenantId: string): Promise<BotProtectionConfig> {
    return this.request('GET', `/api/tenants/${tenantId}/bot-protection`);
  }

  async updateBotCategory(tenantId: string, categoryId: string, enabled: boolean): Promise<void> {
    await this.request<void>(
      'PUT',
      `/api/tenants/${tenantId}/bot-protection/categories/${categoryId}`,
      { enabled }
    );
  }

  async addBotWhitelist(tenantId: string, entry: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/bot-protection/whitelist`, {
      entry,
    });
  }

  async removeBotWhitelist(tenantId: string, entry: string): Promise<void> {
    await this.request<void>(
      'DELETE',
      `/api/tenants/${tenantId}/bot-protection/whitelist/${encodeURIComponent(entry)}`
    );
  }

  async getBotRecentBlocks(tenantId: string): Promise<Array<{
    timestamp: number;
    ip: string;
    category: string;
    user_agent: string;
    path: string;
  }>> {
    const response = await this.request<{ blocks: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/bot-protection/recent-blocks`
    );
    return response.blocks as Array<{
      timestamp: number;
      ip: string;
      category: string;
      user_agent: string;
      path: string;
    }>;
  }

  async getBotAutoBlockConfig(tenantId: string): Promise<{
    mode: 'off' | 'warn' | 'block';
    threshold: number;
    duration_hours: number;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/bot-protection/auto-block`);
  }

  async updateBotAutoBlockConfig(
    tenantId: string,
    config: { mode?: string; threshold?: number; duration_hours?: number }
  ): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/bot-protection/auto-block`, config);
  }

  async resetBotBlockCounts(tenantId: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/bot-protection/auto-block/reset-counts`);
  }

  // --------------------------------------------------------------------------
  // Trust System
  // --------------------------------------------------------------------------

  async getTrustConfig(tenantId: string): Promise<TrustConfig> {
    return this.request('GET', `/api/tenants/${tenantId}/trust`);
  }

  async updateTrustConfig(tenantId: string, config: Partial<TrustConfig>): Promise<void> {
    await this.request<void>('PUT', `/api/tenants/${tenantId}/trust`, config);
  }

  async getTrustStats(tenantId: string): Promise<{
    total_profiles: number;
    by_level: Record<number, number>;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/trust/stats`);
  }

  async getTrustEvents(tenantId: string): Promise<Array<{
    timestamp: number;
    ip_hash: string;
    previous_level: number;
    new_level: number;
    trigger: string;
  }>> {
    const response = await this.request<{ events: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/trust/events`
    );
    return response.events as Array<{
      timestamp: number;
      ip_hash: string;
      previous_level: number;
      new_level: number;
      trigger: string;
    }>;
  }

  async lookupTrustProfile(tenantId: string, ip: string): Promise<{
    level: number;
    clean: number;
    warned: number;
    blocked: number;
    last_request: number;
  }> {
    return this.request('GET', `/api/tenants/${tenantId}/trust/lookup/${ip}`);
  }

  async resetTrustProfile(tenantId: string, ip: string): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/trust/reset/${ip}`);
  }

  async setTrustLevel(tenantId: string, ip: string, level: number): Promise<void> {
    await this.request<void>('POST', `/api/tenants/${tenantId}/trust/set-level/${ip}`, { level });
  }

  // --------------------------------------------------------------------------
  // License Management
  // --------------------------------------------------------------------------

  async getLicense(): Promise<License> {
    return this.request('GET', '/api/admin/license');
  }

  async activateLicense(licenseId: string): Promise<void> {
    await this.request<void>('POST', '/api/admin/license/activate', { license_id: licenseId });
  }

  async lookupLicenses(email: string, password: string): Promise<Array<{
    id: string;
    tier: string;
    max_domains: number;
    expires_at: number;
    bound_instance_id?: string;
  }>> {
    const response = await this.request<{ licenses: unknown[] }>(
      'POST',
      '/api/admin/license/lookup',
      { email, password }
    );
    return response.licenses as Array<{
      id: string;
      tier: string;
      max_domains: number;
      expires_at: number;
      bound_instance_id?: string;
    }>;
  }

  async refreshLicense(): Promise<void> {
    await this.request<void>('POST', '/api/admin/license/refresh');
  }

  async releaseLicense(): Promise<void> {
    await this.request<void>('POST', '/api/admin/license/release');
  }

  async deleteLicense(): Promise<void> {
    await this.request<void>('DELETE', '/api/admin/license');
  }

  // --------------------------------------------------------------------------
  // Notifications
  // --------------------------------------------------------------------------

  async getNotifications(options?: {
    limit?: number;
    offset?: number;
    unread_only?: boolean;
  }): Promise<{ notifications: Notification[]; total: number }> {
    const params = new URLSearchParams();
    if (options?.limit) params.set('limit', String(options.limit));
    if (options?.offset) params.set('offset', String(options.offset));
    if (options?.unread_only) params.set('unread_only', 'true');
    const query = params.toString() ? `?${params}` : '';
    return this.request('GET', `/api/notifications${query}`);
  }

  async getUnreadCount(): Promise<{ count: number }> {
    return this.request('GET', '/api/notifications/unread-count');
  }

  async markNotificationRead(id: string): Promise<void> {
    await this.request<void>('PUT', `/api/notifications/${id}/read`);
  }

  async markAllNotificationsRead(): Promise<void> {
    await this.request<void>('PUT', '/api/notifications/read-all');
  }

  async deleteNotification(id: string): Promise<void> {
    await this.request<void>('DELETE', `/api/notifications/${id}`);
  }

  // --------------------------------------------------------------------------
  // Audit
  // --------------------------------------------------------------------------

  async getAuditLog(tenantId: string): Promise<Array<{
    timestamp: number;
    action: string;
    actor: string;
    details: Record<string, unknown>;
  }>> {
    const response = await this.request<{ audit: unknown[] }>(
      'GET',
      `/api/tenants/${tenantId}/audit`
    );
    return response.audit as Array<{
      timestamp: number;
      action: string;
      actor: string;
      details: Record<string, unknown>;
    }>;
  }
}
