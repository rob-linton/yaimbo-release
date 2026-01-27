import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials, hasSuperAdminCredentials, isSuperAdminAvailable } from '../../../../fixtures/test-data';

/**
 * Security feature tests - simplified to use tenant login where possible.
 * Super admin features that require portal auth are skipped.
 */

// Check super admin availability once at module load
let superAdminAvailable = false;

test.beforeAll(async () => {
  if (hasSuperAdminCredentials()) {
    superAdminAvailable = await isSuperAdminAvailable();
  }
});

test.describe('Security Features - WAF', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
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
    testTenantId = generateTenantId('waf-test');

    await redis.setupTestTenant(testTenantId, testPassword);

    // Login as tenant
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('WAF Page Access', () => {
    test('can navigate to OWASP rules page', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Should be on the page (may show empty state or content)
      expect(page.url()).toContain('/owasp-rules');
    });

    test('can navigate to WAF blocks page', async ({ page }) => {
      await page.goto('/blocks');
      await page.waitForLoadState('networkidle');

      // Should be on the page
      expect(page.url()).toContain('/blocks');
    });
  });
});

test.describe('Security Features - DoS Protection', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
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
    testTenantId = generateTenantId('dos-test');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('DoS Page Access', () => {
    test('can navigate to DoS protection page', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      expect(page.url()).toContain('/dos-protection');
    });
  });
});

test.describe('Security Features - Bot Protection', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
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
    testTenantId = generateTenantId('bot-test');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('Bot Protection Page Access', () => {
    test('can navigate to bot protection page', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      expect(page.url()).toContain('/bot-protection');
    });
  });
});

/**
 * Super Admin Security Tests - requires real portal credentials
 */
test.describe('Security Features - Super Admin', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    test.skip(!superAdminAvailable, 'Super admin not available - yaimbo-web portal may not be running');

    loginPage = new LoginPage(page);

    // Login as super admin
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test('can access global settings page as super admin', async ({ page }) => {
    await page.goto('/settings');
    await page.waitForLoadState('networkidle');

    expect(page.url()).toContain('/settings');

    // Page should be usable
    const pageUsable = await page.locator('body').isVisible();
    expect(pageUsable).toBeTruthy();
  });

  test('can access billing page as super admin', async ({ page }) => {
    await page.goto('/billing');
    await page.waitForLoadState('networkidle');

    // Should be on billing page (super-admin only feature)
    expect(page.url()).toContain('/billing');

    const pageUsable = await page.locator('body').isVisible();
    expect(pageUsable).toBeTruthy();
  });

  test('can access tenants page as super admin', async ({ page }) => {
    await page.goto('/tenants');
    await page.waitForLoadState('networkidle');

    // Should be on tenants page (super-admin only feature)
    expect(page.url()).toContain('/tenants');

    const pageUsable = await page.locator('body').isVisible();
    expect(pageUsable).toBeTruthy();
  });
});
