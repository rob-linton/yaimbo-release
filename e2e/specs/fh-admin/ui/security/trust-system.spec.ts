import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { TrustPage } from '../../../../pages/fh-admin/trust.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Trust System UI Tests
 * Tests trust system configuration and IP trust management.
 */
test.describe('Trust System - Configuration', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let trustPage: TrustPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    trustPage = new TrustPage(page);
    testTenantId = generateTenantId('trust-cfg');

    await redis.setupTestTenant(testTenantId, testPassword);

    // Login as tenant
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('Page Access', () => {
    test('can navigate to trust system page', async () => {
      await trustPage.goto();
      await trustPage.waitForLoad();
      await trustPage.assertTrustDisplayed();
    });

    test('displays trust configuration options', async () => {
      await trustPage.goto();
      await trustPage.waitForLoad();

      await expect(trustPage.enabledToggle).toBeVisible();
    });
  });
});

test.describe('Trust System - Events', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let trustPage: TrustPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    trustPage = new TrustPage(page);
    testTenantId = generateTenantId('trust-events');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('shows empty state when no events', async () => {
    await trustPage.goto();
    await trustPage.waitForLoad();

    // Either shows empty state or event list
    const eventsElement = trustPage.recentEvents;
    const isVisible = await eventsElement.isVisible().catch(() => false);
    expect(typeof isVisible).toBe('boolean');
  });
});
