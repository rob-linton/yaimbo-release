import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { SettingsPage } from '../../../../pages/fh-admin/settings.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials, hasSuperAdminCredentials, isSuperAdminAvailable } from '../../../../fixtures/test-data';

/**
 * Settings UI Tests
 * Tests settings configuration for tenant and global settings.
 */

// Check super admin availability once at module load
let superAdminAvailable = false;

test.beforeAll(async () => {
  if (hasSuperAdminCredentials()) {
    superAdminAvailable = await isSuperAdminAvailable();
  }
});

test.describe('Settings - Tenant Configuration', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let settingsPage: SettingsPage;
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
    settingsPage = new SettingsPage(page);
    testTenantId = generateTenantId('settings');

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
    test('can navigate to settings page', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.assertSettingsDisplayed();
    });

    test('displays tenant settings tab', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();

      await expect(settingsPage.tenantSettingsTab).toBeVisible();
    });
  });

  test.describe('Load Balancer Configuration', () => {
    test('can update dead upstream cooldown', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setDeadUpstreamCooldown(60);
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(config.dead_upstream_cooldown).toBe('60');
    });

    test('can update failures until dead', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setFailuresUntilDead(5);
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(config.failures_until_dead).toBe('5');
    });

    test('can update max retries', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setMaxRetries(3);
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(config.max_retries).toBe('3');
    });

    test('can update max body size', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setMaxBodySize(52428800); // 50MB
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(config.max_body_size).toBe('52428800');
    });
  });

  test.describe('Sticky Sessions', () => {
    test('can toggle WebSocket sticky sessions', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.toggleWsSticky();
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(['true', 'false']).toContain(config.ws_sticky_enabled);
    });

    test('can toggle HTTP sticky sessions', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.toggleHttpSticky();
      await settingsPage.save();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:config`);
      expect(['true', 'false']).toContain(config.http_sticky_enabled);
    });
  });

  test.describe('Metadata', () => {
    test('can set company name', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setCompanyName('Test Company Inc.');
      await settingsPage.save();

      const metadata = await redis.hgetall(`fh:tenant:${testTenantId}:metadata`);
      expect(metadata.company_name).toBe('Test Company Inc.');
    });

    test('can set contact email', async () => {
      await settingsPage.goto();
      await settingsPage.waitForLoad();
      await settingsPage.selectTenantSettingsTab();

      await settingsPage.setContactEmail('contact@example.com');
      await settingsPage.save();

      const metadata = await redis.hgetall(`fh:tenant:${testTenantId}:metadata`);
      expect(metadata.contact_email).toBe('contact@example.com');
    });
  });
});

test.describe('Settings - Profile', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let settingsPage: SettingsPage;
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
    settingsPage = new SettingsPage(page);
    testTenantId = generateTenantId('settings-profile');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can change password', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    const newPassword = 'NewSecurePassword123';
    await settingsPage.changePassword(testPassword, newPassword);

    await settingsPage.waitForSuccess();

    // Verify can login with new password
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, newPassword);
    await loginPage.waitForLoginSuccess();
  });

  test('validates current password before change', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await settingsPage.changePassword('wrongpassword', 'NewPassword123');

    await settingsPage.waitForError();
  });
});

test.describe('Settings - Global Defaults (Super Admin)', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let settingsPage: SettingsPage;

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
    settingsPage = new SettingsPage(page);

    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test('super admin sees Global Settings tab', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await expect(settingsPage.globalSettingsTab).toBeVisible();
  });

  test('super admin can edit default settings', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await settingsPage.selectTenantSettingsTab();
    await settingsPage.selectDefaultSettings();

    // Should be able to edit defaults
    await expect(settingsPage.deadUpstreamCooldownInput).toBeVisible();
  });

  test('super admin can select any tenant', async () => {
    // Create a test tenant
    const testTenantId = generateTenantId('select-test');
    await redis.setupTestTenant(testTenantId, 'TestPassword123');

    try {
      await settingsPage.goto();
      await settingsPage.waitForLoad();

      await settingsPage.selectTenantSettingsTab();
      await settingsPage.selectTenant(testTenantId);

      // Should be editing that tenant's config
      await expect(settingsPage.deadUpstreamCooldownInput).toBeVisible();
    } finally {
      await redis.cleanupTenant(testTenantId);
    }
  });
});

test.describe('Settings - GeoIP (Super Admin)', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let settingsPage: SettingsPage;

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
    settingsPage = new SettingsPage(page);

    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test('can access GeoIP settings', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await settingsPage.selectGlobalSettingsTab();

    await expect(settingsPage.geoipAccountIdInput).toBeVisible();
  });

  test('can set GeoIP credentials', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await settingsPage.selectGlobalSettingsTab();
    await settingsPage.setGeoipCredentials('123456', 'test-license-key');
    await settingsPage.saveGeoipButton.click();

    // Verify in Redis
    const settings = await redis.hgetall('fh:geo:settings');
    expect(settings.account_id).toBe('123456');
  });

  test('displays GeoIP status', async () => {
    await settingsPage.goto();
    await settingsPage.waitForLoad();

    await settingsPage.selectGlobalSettingsTab();

    const status = await settingsPage.getGeoipStatus();
    expect(['ready', 'loading', 'error', 'not_configured', 'unknown']).toContain(status);
  });
});

test.describe('Settings - Quota Presets (Super Admin Agency)', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let settingsPage: SettingsPage;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    // Agency tier required for quota presets
    await redis.setupLicense({ status: 'active', tier: 'agency' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    test.skip(!superAdminAvailable, 'Super admin not available - yaimbo-web portal may not be running');

    loginPage = new LoginPage(page);
    settingsPage = new SettingsPage(page);

    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test('can select quota preset for tenant', async () => {
    const testTenantId = generateTenantId('quota-test');
    await redis.setupTestTenant(testTenantId, 'TestPassword123');

    try {
      await settingsPage.goto();
      await settingsPage.waitForLoad();

      await settingsPage.selectTenantSettingsTab();
      await settingsPage.selectTenant(testTenantId);

      await settingsPage.selectQuotaPreset('Growth');
      await settingsPage.save();

      const metadata = await redis.hgetall(`fh:tenant:${testTenantId}:metadata`);
      expect(metadata.quota_preset).toBe('2'); // Growth is level 2
    } finally {
      await redis.cleanupTenant(testTenantId);
    }
  });
});
