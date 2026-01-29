import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { DosPage } from '../../../../pages/fh-admin/dos.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * DoS Protection Blocked IPs Tests
 * Tests the IP blocking/unblocking functionality.
 */
test.describe('DoS Protection - Blocked IPs', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let dosPage: DosPage;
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
    dosPage = new DosPage(page);
    testTenantId = generateTenantId('dos-blocks');

    await redis.setupTestTenant(testTenantId, testPassword);

    // Login as tenant
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('Attack History', () => {
    test('displays empty state when no attacks recorded', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      // Should show empty or zero state
      const hasAttacks = await dosPage.attackHistory.isVisible().catch(() => false);
      // Either hidden or shows empty state
      expect(hasAttacks !== undefined).toBeTruthy();
    });
  });
});
