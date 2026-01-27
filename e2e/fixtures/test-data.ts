/**
 * Test data factories for E2E tests.
 */

export interface TestTenant {
  id: string;
  password: string;
  email?: string;
  companyName?: string;
}

export interface TestDomain {
  domain: string;
  tenantId: string;
}

export interface TestRoute {
  id: string;
  host: string;
  pathPrefix: string;
  upstream: string;
  priority?: number;
}

export interface TestUser {
  username: string;
  password: string;
  role: 'admin' | 'operator';
}

/**
 * Generate a unique test tenant ID
 */
export function generateTenantId(prefix = 'test'): string {
  return `${prefix}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
}

/**
 * Generate a unique test domain
 */
export function generateDomain(tenantId: string): string {
  return `${tenantId}.test.example.com`;
}

/**
 * Default test tenant for most tests
 */
export const defaultTestTenant: TestTenant = {
  id: 'test-tenant',
  password: 'test123',
  email: 'test@example.com',
  companyName: 'Test Company',
};

/**
 * Super admin credentials (for yaimbo-web linked accounts)
 * These are loaded from .env file - see .env.example
 */
export const superAdminCredentials = {
  email: process.env.TEST_ADMIN_EMAIL || 'admin@example.com',
  password: process.env.TEST_ADMIN_PASSWORD || 'AdminPassword123',
};

/**
 * Check if real super admin credentials are configured
 */
export function hasSuperAdminCredentials(): boolean {
  return !!process.env.TEST_ADMIN_EMAIL && !!process.env.TEST_ADMIN_PASSWORD;
}

/**
 * Cached result of super admin availability check
 */
let superAdminAvailableCache: boolean | null = null;

/**
 * Check if super admin login is available (portal is running and credentials work).
 * This caches the result to avoid repeated slow checks.
 */
export async function isSuperAdminAvailable(): Promise<boolean> {
  if (superAdminAvailableCache !== null) {
    return superAdminAvailableCache;
  }

  if (!hasSuperAdminCredentials()) {
    superAdminAvailableCache = false;
    return false;
  }

  // Try to authenticate via the API to check if portal is available
  const baseUrl = process.env.FH_ADMIN_URL || 'http://localhost:8888';
  try {
    const response = await fetch(`${baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        super_admin_login: true,
        email: superAdminCredentials.email,
        password: superAdminCredentials.password,
      }),
      signal: AbortSignal.timeout(5000),
    });

    superAdminAvailableCache = response.ok;
    if (!response.ok) {
      console.warn('Super admin login check failed - yaimbo-web portal may not be running');
    }
    return superAdminAvailableCache;
  } catch (error) {
    console.warn('Could not check super admin availability - yaimbo-web portal may not be running');
    superAdminAvailableCache = false;
    return false;
  }
}

/**
 * Reset the super admin availability cache (useful for testing)
 */
export function resetSuperAdminCache(): void {
  superAdminAvailableCache = null;
}

/**
 * Team member credentials
 */
export const teamMemberCredentials: TestUser = {
  username: 'testuser',
  password: 'user123',
  role: 'operator',
};

/**
 * Sample route configuration
 */
export const sampleRoute: TestRoute = {
  id: 'test-route',
  host: '*.test.com',
  pathPrefix: '/api',
  upstream: 'http://localhost:3000',
  priority: 100,
};

/**
 * Sample route with multiple upstreams
 */
export const loadBalancedRoute: TestRoute & { upstreams: Array<{ url: string; weight: number }> } = {
  id: 'lb-route',
  host: 'api.test.com',
  pathPrefix: '/',
  upstream: 'http://localhost:3001', // Primary
  upstreams: [
    { url: 'http://localhost:3001', weight: 2 },
    { url: 'http://localhost:3002', weight: 1 },
  ],
  priority: 50,
};
