import { test as base } from '@playwright/test';
import { RedisHelper } from '../helpers/redis.helper';
import { PostgresHelper } from '../helpers/postgres.helper';
import { FhAdminApiClient } from '../helpers/fh-admin-api.helper';
import { YaimboApiClient } from '../helpers/yaimbo-api.helper';
import { defaultTestTenant, superAdminCredentials } from './test-data';

/**
 * API test fixtures for fh-admin and yaimbo-web.
 * These fixtures provide authenticated API clients without browser context.
 */
export type ApiFixtures = {
  // Database helpers
  redis: RedisHelper;
  postgres: PostgresHelper;

  // Unauthenticated API clients
  fhAdminApi: FhAdminApiClient;
  yaimboApi: YaimboApiClient;

  // Pre-authenticated API clients
  tenantApi: FhAdminApiClient;
  superAdminApi: FhAdminApiClient;
  teamMemberApi: FhAdminApiClient;

  // Yaimbo-web authenticated clients
  customerApi: YaimboApiClient;
  developerApi: YaimboApiClient;
};

/**
 * Extended test with API fixtures
 */
export const test = base.extend<ApiFixtures>({
  // ==========================================================================
  // Database Helpers
  // ==========================================================================

  redis: async ({}, use) => {
    const redis = new RedisHelper();
    await use(redis);
    await redis.disconnect();
  },

  postgres: async ({}, use) => {
    const postgres = new PostgresHelper();

    // Only connect if DATABASE_URL is set
    if (process.env.DATABASE_URL) {
      await postgres.connect();
    }

    await use(postgres);

    if (process.env.DATABASE_URL) {
      await postgres.disconnect();
    }
  },

  // ==========================================================================
  // Unauthenticated API Clients
  // ==========================================================================

  fhAdminApi: async ({}, use) => {
    const client = new FhAdminApiClient();
    await client.init();
    await use(client);
    await client.dispose();
  },

  yaimboApi: async ({}, use) => {
    const client = new YaimboApiClient();
    await client.init();
    await use(client);
    await client.dispose();
  },

  // ==========================================================================
  // Pre-authenticated fh-admin API Clients
  // ==========================================================================

  /**
   * API client authenticated as the default tenant admin
   */
  tenantApi: async ({}, use) => {
    const client = new FhAdminApiClient();
    await client.init();

    // Login as tenant
    await client.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);

    await use(client);
    await client.dispose();
  },

  /**
   * API client authenticated as super admin.
   * This may fail if yaimbo-web portal is not running.
   * Tests using this fixture should check if the client is authenticated.
   */
  superAdminApi: async ({}, use) => {
    const client = new FhAdminApiClient();
    await client.init();

    // Try to login as super admin - may fail if portal is not running
    try {
      await client.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    } catch (error) {
      // Log the error but don't fail - tests should skip if not authenticated
      console.warn('Could not authenticate superAdminApi - yaimbo-web portal may not be running');
      console.warn('Tests requiring super admin access will be skipped');
    }

    await use(client);
    await client.dispose();
  },

  /**
   * API client authenticated as team member (operator role)
   */
  teamMemberApi: async ({ redis }, use) => {
    const client = new FhAdminApiClient();
    await client.init();

    // Ensure team member exists
    const username = 'api-test-operator';
    const password = 'operator-pass-123';
    await redis.setupTestUser(defaultTestTenant.id, username, password, 'operator');

    // Login as team member
    await client.loginAsTeamMember(defaultTestTenant.id, username, password);

    await use(client);
    await client.dispose();
  },

  // ==========================================================================
  // Pre-authenticated yaimbo-web API Clients
  // ==========================================================================

  /**
   * API client authenticated as a regular customer
   */
  customerApi: async ({ postgres }, use) => {
    const client = new YaimboApiClient();
    await client.init();

    // Use test credentials from environment or defaults
    const email = process.env.TEST_CUSTOMER_EMAIL || 'customer@example.com';
    const password = process.env.TEST_CUSTOMER_PASSWORD || 'CustomerPass123';

    // Try to login (may fail if no yaimbo-web running)
    try {
      await client.login(email, password);
    } catch {
      // Leave unauthenticated if login fails
      console.warn('Could not authenticate customerApi - yaimbo-web may not be running');
    }

    await use(client);
    await client.dispose();
  },

  /**
   * API client authenticated as a developer (admin access)
   */
  developerApi: async ({ postgres }, use) => {
    const client = new YaimboApiClient();
    await client.init();

    // Developers need to be set up in PostgreSQL with is_developer=true
    // For now, try to use environment credentials
    const email = process.env.TEST_DEVELOPER_EMAIL || 'developer@example.com';
    const password = process.env.TEST_DEVELOPER_PASSWORD || 'DeveloperPass123';

    try {
      await client.login(email, password);
    } catch {
      // Leave unauthenticated if login fails
      console.warn('Could not authenticate developerApi - yaimbo-web may not be running');
    }

    await use(client);
    await client.dispose();
  },
});

export { expect } from '@playwright/test';

// ==========================================================================
// Utility Functions for API Tests
// ==========================================================================

/**
 * Generate a unique test ID for isolation
 */
export function uniqueTestId(prefix: string = 'test'): string {
  return `${prefix}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
}

/**
 * Wait for a condition with timeout
 */
export async function waitFor<T>(
  fn: () => Promise<T>,
  options: { timeout?: number; interval?: number; message?: string } = {}
): Promise<T> {
  const timeout = options.timeout || 10000;
  const interval = options.interval || 100;
  const startTime = Date.now();

  while (true) {
    try {
      return await fn();
    } catch (error) {
      if (Date.now() - startTime > timeout) {
        throw new Error(options.message || `Timeout waiting for condition: ${error}`);
      }
      await new Promise((resolve) => setTimeout(resolve, interval));
    }
  }
}

/**
 * Retry a function with exponential backoff
 */
export async function retry<T>(
  fn: () => Promise<T>,
  options: { retries?: number; delay?: number; backoff?: number } = {}
): Promise<T> {
  const retries = options.retries || 3;
  const delay = options.delay || 100;
  const backoff = options.backoff || 2;

  let lastError: Error | undefined;

  for (let attempt = 0; attempt <= retries; attempt++) {
    try {
      return await fn();
    } catch (error) {
      lastError = error as Error;
      if (attempt < retries) {
        await new Promise((resolve) => setTimeout(resolve, delay * Math.pow(backoff, attempt)));
      }
    }
  }

  throw lastError;
}
