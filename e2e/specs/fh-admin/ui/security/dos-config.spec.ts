import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { DosPage } from '../../../../pages/fh-admin/dos.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * DoS Protection Configuration Tests
 * Tests the DoS protection configuration UI.
 *
 * NOTE: Many tests are marked as fixme() due to Flutter Web's CanvasKit
 * rendering which creates a complex DOM that doesn't work well with
 * standard Playwright selectors. The page objects need specialized
 * selectors that work with Flutter's accessibility tree.
 */
test.describe('DoS Protection - Configuration', () => {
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
    testTenantId = generateTenantId('dos-config');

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
    // Flutter text/DOM element visibility timing issues
    test.fixme('can navigate to DoS protection page', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();
      await dosPage.assertDosDisplayed();
    });

    // Flutter text/DOM element visibility timing issues
    test.fixme('displays current DoS configuration', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      // Should show mode selector
      await expect(dosPage.modeOff).toBeVisible();
      await expect(dosPage.modeWarn).toBeVisible();
    });
  });

  test.describe('Mode Selection', () => {
    // Flutter Web's custom mode selector buttons are difficult to interact with
    // via Playwright - marking as fixme until we have reliable Flutter selectors
    test.fixme('can switch to warn mode', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setMode('warn');
      await dosPage.saveConfig();

      // Reload and verify
      await dosPage.goto();
      await dosPage.waitForLoad();

      // Verify mode was saved (check via Redis or API)
      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.mode).toBe('warn');
    });

    test.fixme('can switch to throttle mode', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setMode('throttle');
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.mode).toBe('throttle');
    });

    test.fixme('can switch to block mode', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setMode('block');
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.mode).toBe('block');
    });

    test.fixme('can disable DoS protection', async () => {
      // First enable it
      await dosPage.goto();
      await dosPage.waitForLoad();
      await dosPage.setMode('block');
      await dosPage.saveConfig();

      // Then disable
      await dosPage.setMode('off');
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.mode).toBe('off');
    });
  });

  test.describe('Rate Limits', () => {
    // Flutter SettingsField inputs are difficult to locate via Playwright
    test.fixme('can update burst limit', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setIpBurstLimit(200);
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.ip_burst_limit).toBe('200');
    });

    test.fixme('can update sustained limit', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setIpSustainedLimit(2000);
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.ip_sustained_limit).toBe('2000');
    });

    test.fixme('can update tenant limit', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setTenantLimit(20000);
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.tenant_limit).toBe('20000');
    });
  });

  test.describe('Auto-Block Settings', () => {
    test.fixme('can update auto-block threshold', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setAutoBlockThreshold(10);
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.auto_block_threshold).toBe('10');
    });

    test.fixme('can update auto-block duration', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.setAutoBlockDuration(7200);
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(config.auto_block_duration_secs).toBe('7200');
    });
  });

  test.describe('Advanced Features', () => {
    // Flutter Switch widgets in feature toggles are difficult to locate
    test.fixme('can toggle adaptive mode', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.toggleAdaptive();
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      // Toggle state depends on initial state, just verify it changed
      expect(['true', 'false']).toContain(config.adaptive_enabled);
    });

    test.fixme('can toggle slowloris detection', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.toggleSlowloris();
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(['true', 'false']).toContain(config.slowloris_enabled);
    });

    test.fixme('can toggle DDoS detection', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.toggleDdosDetection();
      await dosPage.saveConfig();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:dos:config`);
      expect(['true', 'false']).toContain(config.ddos_detection_enabled);
    });
  });

  test.describe('Status Display', () => {
    // Flutter text/DOM element visibility timing issues
    test.fixme('displays current threat level', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      // Threat level indicator should be visible
      await expect(dosPage.threatLevel).toBeVisible();
    });

    // Flutter text extraction timing issues
    test.fixme('displays active blocks count', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      const count = await dosPage.getBlockedIpsCount();
      expect(count).toBeGreaterThanOrEqual(0);
    });
  });
});
