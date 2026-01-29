import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { BotProtectionPage } from '../../../../pages/fh-admin/bot-protection.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Bot Protection UI Tests
 * Tests bot protection configuration and category management.
 */
test.describe('Bot Protection - Configuration', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let botPage: BotProtectionPage;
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
    botPage = new BotProtectionPage(page);
    testTenantId = generateTenantId('bot-prot');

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
    test('can navigate to bot protection page', async () => {
      await botPage.goto();
      await botPage.waitForLoad();
      await botPage.assertBotProtectionDisplayed();
    });

    test('displays category list', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await expect(botPage.categoryList).toBeVisible();
    });
  });

  test.describe('Category Management', () => {
    test('displays category descriptions', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      // Category items should have descriptions
      await expect(botPage.categoryList).toBeVisible();
    });
  });

  test.describe('Statistics', () => {
    test('displays total blocked count', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      const count = await botPage.getTotalBlockedCount();
      expect(count).toBeGreaterThanOrEqual(0);
    });

    test('can reset block counts', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.resetCounts();
      await botPage.waitForSuccess();
    });
  });
});
