import { test as base, Page, BrowserContext } from '@playwright/test';
import { RedisHelper } from '../helpers/redis.helper';
import { defaultTestTenant, superAdminCredentials, teamMemberCredentials } from './test-data';

/**
 * Extended test fixtures with authentication helpers.
 */
export type AuthFixtures = {
  /** Page with tenant admin authentication */
  tenantPage: Page;
  /** Page with super admin authentication */
  superAdminPage: Page;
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

  // Wait for login form to be ready
  // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
  await page.waitForSelector('[flt-semantics-identifier="login-tenant-id-input"], input[type="text"]', {
    state: 'visible',
    timeout: 10000,
  });

  // Try using Flutter semantics identifiers first, fall back to generic selectors
  const tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]').or(
    page.locator('input[type="text"]').first()
  );
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]').or(
    page.locator('input[type="password"]')
  );
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]').or(
    page.locator('button:has-text("Sign In"), button:has-text("Login")')
  );

  await tenantIdInput.fill(tenantId);
  await passwordInput.fill(password);
  await submitButton.click();

  // Wait for navigation to dashboard
  await page.waitForURL('/', { timeout: 15000 });
}

/**
 * Login as super admin (yaimbo-web account)
 */
async function loginAsSuperAdmin(page: Page, email: string, password: string): Promise<void> {
  await page.goto('/login');

  // Switch to super admin tab
  // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
  const superAdminTab = page.locator('[flt-semantics-identifier="login-super-admin-tab"]').or(
    page.locator('text=Super Admin').or(page.locator('text=Administrator'))
  );
  await superAdminTab.click();

  // Wait for email input to appear
  await page.waitForSelector('[flt-semantics-identifier="login-email-input"], input[type="email"]', {
    state: 'visible',
    timeout: 5000,
  });

  const emailInput = page.locator('[flt-semantics-identifier="login-email-input"]').or(
    page.locator('input[type="email"]')
  );
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]').or(
    page.locator('input[type="password"]')
  );
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]').or(
    page.locator('button:has-text("Sign In"), button:has-text("Login")')
  );

  await emailInput.fill(email);
  await passwordInput.fill(password);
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

  // Enable team member mode
  // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
  const teamMemberCheckbox = page.locator('[flt-semantics-identifier="login-team-member-checkbox"]').or(
    page.locator('text=Login as team member').locator('..').locator('input[type="checkbox"]')
  );
  await teamMemberCheckbox.check();

  // Fill credentials
  const tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]').or(
    page.locator('input[type="text"]').first()
  );
  const usernameInput = page.locator('[flt-semantics-identifier="login-username-input"]').or(
    page.locator('input[type="text"]').nth(1)
  );
  const passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]').or(
    page.locator('input[type="password"]')
  );
  const submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]').or(
    page.locator('button:has-text("Sign In"), button:has-text("Login")')
  );

  await tenantIdInput.fill(tenantId);
  await usernameInput.fill(username);
  await passwordInput.fill(password);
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

  // Page authenticated as super admin
  superAdminPage: async ({ browser }, use) => {
    const context = await browser.newContext();
    const page = await context.newPage();

    await loginAsSuperAdmin(page, superAdminCredentials.email, superAdminCredentials.password);

    await use(page);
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
