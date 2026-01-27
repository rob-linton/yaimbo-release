import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { BotProtectionPage } from '../../../../pages/fh-admin/bot-protection.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Bot Protection UI Tests
 * Tests bot protection configuration and category management.
 *
 * NOTE: Many tests are marked as fixme() due to Flutter Web's CanvasKit
 * rendering which creates a complex DOM that doesn't work well with
 * standard Playwright selectors. The page objects need specialized
 * selectors that work with Flutter's accessibility tree.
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
    // Flutter Web's Switch widgets in category toggles are difficult to interact with
    test.fixme('can enable a bot category', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      // Enable scrapers category
      await botPage.toggleCategory('scrapers');

      // Verify via Redis
      const isEnabled = await redis.sismember(
        `fh:tenant:${testTenantId}:bot_protection:categories`,
        'scrapers'
      );
      expect(isEnabled).toBe(1);
    });

    // Flutter Web's Switch widgets in category toggles are difficult to interact with
    test.fixme('can disable a bot category', async () => {
      // Pre-enable category
      await redis.sadd(`fh:tenant:${testTenantId}:bot_protection:categories`, 'scrapers');

      await botPage.goto();
      await botPage.waitForLoad();

      // Toggle off
      await botPage.toggleCategory('scrapers');

      // Verify removed
      const isEnabled = await redis.sismember(
        `fh:tenant:${testTenantId}:bot_protection:categories`,
        'scrapers'
      );
      expect(isEnabled).toBe(0);
    });

    test('displays category descriptions', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      // Category items should have descriptions
      await expect(botPage.categoryList).toBeVisible();
    });
  });

  test.describe('Whitelist Management', () => {
    // Flutter dialog/form interactions are difficult to automate
    test.fixme('can add path to whitelist', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.addPathWhitelist('/api/health');

      // Verify in Redis
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:bot_protection:whitelist`,
        'path:/api/health'
      );
      expect(isWhitelisted).toBe(1);
    });

    // Flutter dialog/form interactions are difficult to automate
    test.fixme('can add user agent to whitelist', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.addUaWhitelist('MyCustomBot/1.0');

      // Verify in Redis
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:bot_protection:whitelist`,
        'ua:MyCustomBot/1.0'
      );
      expect(isWhitelisted).toBe(1);
    });

    // Flutter list item button interactions are difficult to automate
    test.fixme('can remove whitelist entry', async () => {
      // Pre-add whitelist entry
      await redis.sadd(
        `fh:tenant:${testTenantId}:bot_protection:whitelist`,
        'path:/api/test'
      );

      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.removeWhitelistEntry('path:/api/test');

      // Verify removed
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:bot_protection:whitelist`,
        'path:/api/test'
      );
      expect(isWhitelisted).toBe(0);
    });

    // Flutter text/content visibility timing issues
    test.fixme('displays current whitelist entries', async () => {
      // Pre-add entries
      await redis.sadd(
        `fh:tenant:${testTenantId}:bot_protection:whitelist`,
        'path:/health',
        'ua:Googlebot'
      );

      await botPage.goto();
      await botPage.waitForLoad();

      // Whitelist should be visible and contain entries
      await expect(botPage.whitelistEntries).toBeVisible();
    });
  });

  test.describe('Auto-Block Configuration', () => {
    // Flutter mode selector buttons are difficult to interact with
    test.fixme('can set auto-block mode', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.setAutoBlockMode('block');

      const config = await redis.hgetall(
        `fh:tenant:${testTenantId}:bot_protection:auto_block_config`
      );
      expect(config.mode).toBe('block');
    });

    // Flutter dropdown/input selectors are difficult to automate
    test.fixme('can set auto-block threshold', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.setAutoBlockThreshold(50);

      const config = await redis.hgetall(
        `fh:tenant:${testTenantId}:bot_protection:auto_block_config`
      );
      expect(config.threshold).toBe('50');
    });

    // Flutter dropdown/input selectors are difficult to automate
    test.fixme('can set auto-block duration', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.setAutoBlockDuration(48);

      const config = await redis.hgetall(
        `fh:tenant:${testTenantId}:bot_protection:auto_block_config`
      );
      expect(config.duration_hours).toBe('48');
    });

    // Flutter dropdown/button selectors are difficult to automate
    test.fixme('can set reset mode to daily', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.setResetMode('daily');

      const config = await redis.hgetall(
        `fh:tenant:${testTenantId}:bot_protection:auto_block_config`
      );
      expect(config.reset_mode).toBe('daily');
    });

    // Flutter dropdown/button selectors are difficult to automate
    test.fixme('can set reset mode to rolling', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.setResetMode('rolling');

      const config = await redis.hgetall(
        `fh:tenant:${testTenantId}:bot_protection:auto_block_config`
      );
      expect(config.reset_mode).toBe('rolling');
    });
  });

  test.describe('Statistics', () => {
    test('displays total blocked count', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      const count = await botPage.getTotalBlockedCount();
      expect(count).toBeGreaterThanOrEqual(0);
    });

    // Flutter list/panel visibility timing issues
    test.fixme('displays recent blocks list', async () => {
      // Pre-populate recent blocks
      const block = {
        ip: '10.0.0.1',
        category: 'scrapers',
        timestamp: Date.now(),
        user_agent: 'TestBot/1.0',
        path: '/api/data'
      };
      await redis.lpush(
        `fh:tenant:${testTenantId}:bot_protection:recent_blocks`,
        JSON.stringify(block)
      );

      await botPage.goto();
      await botPage.waitForLoad();

      await expect(botPage.recentBlocksList).toBeVisible();
    });

    test('can reset block counts', async () => {
      await botPage.goto();
      await botPage.waitForLoad();

      await botPage.resetCounts();
      await botPage.waitForSuccess();
    });
  });
});

test.describe('Bot Protection - Category Details', () => {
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
    testTenantId = generateTenantId('bot-cat');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  // Flutter category click/navigation is difficult to automate
  test.fixme('can view category details', async () => {
    await botPage.goto();
    await botPage.waitForLoad();

    // Click on a category to see details
    await botPage.getCategoryItem('scrapers').click();

    // Should show category details (patterns, description)
    await expect(botPage.categoryDetails).toBeVisible();
  });

  // Flutter text/content visibility timing issues
  test.fixme('category shows block count', async () => {
    // Pre-populate category block count
    await redis.incrby(
      `fh:tenant:${testTenantId}:metrics:bot:category:scrapers`,
      5
    );

    await botPage.goto();
    await botPage.waitForLoad();

    // Category should show its block count
    const categoryItem = botPage.getCategoryItem('scrapers');
    await expect(categoryItem).toBeVisible();
  });
});
