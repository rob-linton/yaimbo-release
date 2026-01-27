import { test as base, Page, BrowserContext } from '@playwright/test';
import { RedisHelper } from '../helpers/redis.helper';
import { flutterFill } from '../helpers/flutter.helper';
import { defaultTestTenant, superAdminCredentials, teamMemberCredentials } from './test-data';

/**
 * Page with authentication status tracking
 */
export interface AuthenticatedPage {
  page: Page;
  isAuthenticated: boolean;
}

/**
 * Extended test fixtures with authentication helpers.
 */
export type AuthFixtures = {
  /** Page with tenant admin authentication */
  tenantPage: Page;
  /** Page with super admin authentication (check isAuthenticated before use) */
  superAdminPage: AuthenticatedPage;
  /** Page with team member (operator) authentication */
  teamMemberPage: Page;
  /** Fresh page without authentication */
  freshPage: Page;
  /** Redis helper for test setup */
  redis: RedisHelper;
};

/**
 * Storage state paths for cached auth sessions
 */
const AUTH_STORAGE = {
  tenant: '.auth/tenant-admin.json',
  superAdmin: '.auth/super-admin.json',
  teamMember: '.auth/team-member.json',
};

/**
 * Login as tenant admin
 */
async function loginAsTenant(page: Page, tenantId: string, password: string): Promise<void> {
  await page.goto('/login');
  await page.waitForLoadState('networkidle');

  // Wait for login form to be ready
  // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
  await page.waitForSelector('[flt-semantics-identifier="login-tenant-id-input"]', {
    state: 'visible',
    timeout: 10000,
  });

  // Use Flutter semantics identifiers
  const tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]');
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]');
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]');

  // Use Flutter-compatible fill method
  await flutterFill(page, tenantIdInput, tenantId);
  await flutterFill(page, passwordInput, password);
  await submitButton.click();

  // Wait for navigation to dashboard
  await page.waitForURL('/', { timeout: 15000 });
}

/**
 * Login as super admin (yaimbo-web account)
 */
async function loginAsSuperAdmin(page: Page, email: string, password: string): Promise<void> {
  await page.goto('/login');
  await page.waitForLoadState('networkidle');

  // Switch to super admin tab
  // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
  const superAdminTab = page.locator('[flt-semantics-identifier="login-super-admin-tab"]');
  await superAdminTab.click();

  // Wait for email input to appear
  await page.waitForSelector('[flt-semantics-identifier="login-email-input"]', {
    state: 'visible',
    timeout: 5000,
  });

  const emailInput = page.locator('[flt-semantics-identifier="login-email-input"]');
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]');
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]');

  // Use Flutter-compatible fill method
  await flutterFill(page, emailInput, email);
  await flutterFill(page, passwordInput, password);
  await submitButton.click();

  // Wait for navigation to dashboard
  await page.waitForURL('/', { timeout: 15000 });
}

/**
 * Login as team member
 */
async function loginAsTeamMember(
  page: Page,
  tenantId: string,
  username: string,
  password: string
): Promise<void> {
  await page.goto('/login');
  await page.waitForLoadState('networkidle');

  // Wait for form to be ready
  await page.waitForSelector('[flt-semantics-identifier="login-team-member-checkbox"]', {
    state: 'visible',
    timeout: 10000,
  });

  // Enable team member mode by clicking checkbox
  const teamMemberCheckbox = page.locator('[flt-semantics-identifier="login-team-member-checkbox"]');
  await teamMemberCheckbox.click();

  // Wait for username field to appear
  await page.waitForSelector('[flt-semantics-identifier="login-username-input"]', {
    state: 'visible',
    timeout: 5000,
  });

  // Fill credentials using Flutter-compatible method
  const tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]');
  const usernameInput = page.locator('[flt-semantics-identifier="login-username-input"]');
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]');
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]');

  await flutterFill(page, tenantIdInput, tenantId);
  await flutterFill(page, usernameInput, username);
  await flutterFill(page, passwordInput, password);
  await submitButton.click();

  // Wait for navigation to dashboard
  await page.waitForURL('/', { timeout: 15000 });
}

/**
 * Extended test with authentication fixtures
 */
export const test = base.extend<AuthFixtures>({
  // Redis helper - created fresh for each test
  redis: async ({}, use) => {
    const redis = new RedisHelper();
    await use(redis);
    await redis.disconnect();
  },

  // Fresh page without any authentication
  freshPage: async ({ browser }, use) => {
    const context = await browser.newContext();
    const page = await context.newPage();
    await use(page);
    await context.close();
  },

  // Page authenticated as tenant admin
  tenantPage: async ({ browser }, use) => {
    const context = await browser.newContext();
    const page = await context.newPage();

    await loginAsTenant(page, defaultTestTenant.id, defaultTestTenant.password);

    await use(page);
    await context.close();
  },

  // Page authenticated as super admin (with graceful failure handling)
  superAdminPage: async ({ browser }, use) => {
    const context = await browser.newContext();
    const page = await context.newPage();
    let isAuthenticated = false;

    try {
      await loginAsSuperAdmin(page, superAdminCredentials.email, superAdminCredentials.password);
      isAuthenticated = true;
    } catch (error) {
      console.warn('Could not authenticate superAdminPage - yaimbo-web portal may not be running');
      console.warn('Tests requiring super admin UI access will be skipped');
      // Navigate to a neutral page so the fixture is usable for skip checks
      await page.goto('/login').catch(() => {});
    }

    await use({ page, isAuthenticated });
    await context.close();
  },

  // Page authenticated as team member
  teamMemberPage: async ({ browser, redis }, use) => {
    // Ensure team member exists
    await redis.setupTestUser(
      defaultTestTenant.id,
      teamMemberCredentials.username,
      teamMemberCredentials.password,
      teamMemberCredentials.role
    );

    const context = await browser.newContext();
    const page = await context.newPage();

    await loginAsTeamMember(
      page,
      defaultTestTenant.id,
      teamMemberCredentials.username,
      teamMemberCredentials.password
    );

    await use(page);
    await context.close();
  },
});

export { expect } from '@playwright/test';
