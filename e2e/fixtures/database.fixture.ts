import { test as base } from '@playwright/test';
import { PostgresHelper } from '../helpers/postgres.helper';
import * as bcrypt from 'bcryptjs';

/**
 * Database fixtures for yaimbo-web PostgreSQL tests.
 * Provides helpers for setting up and tearing down test data.
 */
export type DatabaseFixtures = {
  postgres: PostgresHelper;
  testCustomer: TestCustomer;
  testDeveloper: TestCustomer;
  testLicense: TestLicense;
};

export interface TestCustomer {
  id: string;
  email: string;
  password: string;
  passwordHash: string;
  isDeveloper: boolean;
}

export interface TestLicense {
  id: string;
  customerId: string;
  tier: string;
  maxDomains: number;
  expiresAt: Date;
}

/**
 * Generate a unique email for test isolation
 */
function uniqueEmail(prefix: string = 'test'): string {
  return `${prefix}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}@test.local`;
}

/**
 * Extended test with database fixtures
 */
export const test = base.extend<DatabaseFixtures>({
  postgres: async ({}, use) => {
    const postgres = new PostgresHelper();

    if (!process.env.DATABASE_URL) {
      throw new Error('DATABASE_URL environment variable is required for database fixtures');
    }

    await postgres.connect();
    await postgres.initSchema();

    await use(postgres);

    await postgres.disconnect();
  },

  /**
   * A regular test customer (not developer)
   */
  testCustomer: async ({ postgres }, use) => {
    const email = uniqueEmail('customer');
    const password = 'TestPass123!';
    const passwordHash = bcrypt.hashSync(password, 10);

    const id = await postgres.setupTestCustomer(email, passwordHash, {
      isDeveloper: false,
      emailVerified: true,
    });

    await use({
      id,
      email,
      password,
      passwordHash,
      isDeveloper: false,
    });

    // Cleanup
    await postgres.deleteCustomer(email);
  },

  /**
   * A developer customer (admin access)
   */
  testDeveloper: async ({ postgres }, use) => {
    const email = uniqueEmail('developer');
    const password = 'DevPass456!';
    const passwordHash = bcrypt.hashSync(password, 10);

    const id = await postgres.setupDeveloperCustomer(email, passwordHash);

    await use({
      id,
      email,
      password,
      passwordHash,
      isDeveloper: true,
    });

    // Cleanup
    await postgres.deleteCustomer(email);
  },

  /**
   * A test license (requires testCustomer)
   */
  testLicense: async ({ postgres, testCustomer }, use) => {
    const expiresAt = new Date();
    expiresAt.setFullYear(expiresAt.getFullYear() + 1);

    const id = await postgres.setupTestLicense(testCustomer.id, {
      tier: 'professional',
      maxDomains: 10,
      maxTenants: 2,
      apiAccess: true,
      status: 'active',
      expiresInDays: 365,
    });

    await use({
      id,
      customerId: testCustomer.id,
      tier: 'professional',
      maxDomains: 10,
      expiresAt,
    });

    // Note: License is cleaned up when customer is deleted (CASCADE)
  },
});

export { expect } from '@playwright/test';

// ==========================================================================
// Test Data Factories
// ==========================================================================

/**
 * Factory for creating test customers with specific configurations
 */
export class CustomerFactory {
  constructor(private postgres: PostgresHelper) {}

  /**
   * Create a verified customer
   */
  async createVerified(options: { email?: string; isDeveloper?: boolean } = {}): Promise<TestCustomer> {
    const email = options.email || uniqueEmail('verified');
    const password = 'FactoryPass123!';
    const passwordHash = bcrypt.hashSync(password, 10);

    const id = await this.postgres.setupTestCustomer(email, passwordHash, {
      isDeveloper: options.isDeveloper ?? false,
      emailVerified: true,
    });

    return { id, email, password, passwordHash, isDeveloper: options.isDeveloper ?? false };
  }

  /**
   * Create an unverified customer
   */
  async createUnverified(options: { email?: string } = {}): Promise<TestCustomer> {
    const email = options.email || uniqueEmail('unverified');
    const password = 'FactoryPass123!';
    const passwordHash = bcrypt.hashSync(password, 10);

    const id = await this.postgres.setupTestCustomer(email, passwordHash, {
      isDeveloper: false,
      emailVerified: false,
    });

    return { id, email, password, passwordHash, isDeveloper: false };
  }

  /**
   * Create a Stripe customer
   */
  async createWithStripe(stripeCustomerId: string, options: { email?: string } = {}): Promise<TestCustomer> {
    const email = options.email || uniqueEmail('stripe');
    const password = 'FactoryPass123!';
    const passwordHash = bcrypt.hashSync(password, 10);

    const id = await this.postgres.setupTestCustomer(email, passwordHash, {
      isDeveloper: false,
      emailVerified: true,
      stripeCustomerId,
    });

    return { id, email, password, passwordHash, isDeveloper: false };
  }
}

/**
 * Factory for creating test licenses with specific configurations
 */
export class LicenseFactory {
  constructor(private postgres: PostgresHelper) {}

  /**
   * Create an active license
   */
  async createActive(customerId: string, tier: string = 'professional'): Promise<TestLicense> {
    const expiresAt = new Date();
    expiresAt.setFullYear(expiresAt.getFullYear() + 1);

    const id = await this.postgres.setupTestLicense(customerId, {
      tier,
      status: 'active',
      expiresInDays: 365,
    });

    return { id, customerId, tier, maxDomains: 10, expiresAt };
  }

  /**
   * Create an expired license
   */
  async createExpired(customerId: string, tier: string = 'professional'): Promise<TestLicense> {
    const expiresAt = new Date();
    expiresAt.setDate(expiresAt.getDate() - 1);

    const id = await this.postgres.setupTestLicense(customerId, {
      tier,
      status: 'expired',
      expiresInDays: -1,
    });

    return { id, customerId, tier, maxDomains: 10, expiresAt };
  }

  /**
   * Create a license expiring soon
   */
  async createExpiringSoon(customerId: string, daysRemaining: number = 7): Promise<TestLicense> {
    const expiresAt = new Date();
    expiresAt.setDate(expiresAt.getDate() + daysRemaining);

    const id = await this.postgres.setupTestLicense(customerId, {
      tier: 'professional',
      status: 'active',
      expiresInDays: daysRemaining,
    });

    return { id, customerId, tier: 'professional', maxDomains: 10, expiresAt };
  }

  /**
   * Create a bound license
   */
  async createBound(customerId: string, instanceId: string): Promise<TestLicense> {
    const expiresAt = new Date();
    expiresAt.setFullYear(expiresAt.getFullYear() + 1);

    const id = await this.postgres.setupTestLicense(customerId, {
      tier: 'professional',
      status: 'active',
      expiresInDays: 365,
      boundInstanceId: instanceId,
    });

    return { id, customerId, tier: 'professional', maxDomains: 10, expiresAt };
  }

  /**
   * Create a free tier license
   */
  async createFree(customerId: string): Promise<TestLicense> {
    const expiresAt = new Date();
    expiresAt.setFullYear(expiresAt.getFullYear() + 100); // Effectively never expires

    const id = await this.postgres.setupTestLicense(customerId, {
      tier: 'free',
      maxDomains: 1,
      maxTenants: 1,
      apiAccess: false,
      status: 'active',
      type: 'free',
      expiresInDays: 36500,
    });

    return { id, customerId, tier: 'free', maxDomains: 1, expiresAt };
  }
}
