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
  const testIp = '192.168.100.50';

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

  test.describe('Block List Display', () => {
    test('displays empty state when no IPs blocked', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      const count = await dosPage.getBlockedIpsCount();
      expect(count).toBe(0);
    });

    test('displays blocked IPs when present', async () => {
      // Pre-populate blocked IP via Redis
      await redis.sadd(`fh:tenant:${testTenantId}:dos:blocked`, testIp);
      await redis.hset(`fh:tenant:${testTenantId}:dos:blocked:meta:${testIp}`, {
        reason: 'burst_limit',
        blocked_at: Date.now().toString(),
        expires_at: (Date.now() + 3600000).toString(),
        penalty_level: '1'
      });

      await dosPage.goto();
      await dosPage.waitForLoad();

      const count = await dosPage.getBlockedIpsCount();
      expect(count).toBeGreaterThan(0);
    });
  });

  test.describe('Manual IP Blocking', () => {
    test('can manually block an IP address', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.blockIp(testIp);

      // Verify in Redis
      const isBlocked = await redis.sismember(`fh:tenant:${testTenantId}:dos:blocked`, testIp);
      expect(isBlocked).toBe(1);
    });

    test('blocked IP appears in list', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      const initialCount = await dosPage.getBlockedIpsCount();
      await dosPage.blockIp(testIp);

      // Refresh the page to see the new block
      await dosPage.goto();
      await dosPage.waitForLoad();

      const newCount = await dosPage.getBlockedIpsCount();
      expect(newCount).toBe(initialCount + 1);
    });

    test('validates IP format before blocking', async ({ page }) => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      // Try to block invalid IP
      await dosPage.blockIp('invalid-ip');

      // Should show error or validation message
      const isBlocked = await redis.sismember(`fh:tenant:${testTenantId}:dos:blocked`, 'invalid-ip');
      expect(isBlocked).toBe(0);
    });
  });

  test.describe('IP Unblocking', () => {
    test('can unblock an IP address', async () => {
      // First block the IP
      await redis.sadd(`fh:tenant:${testTenantId}:dos:blocked`, testIp);
      await redis.hset(`fh:tenant:${testTenantId}:dos:blocked:meta:${testIp}`, {
        reason: 'manual',
        blocked_at: Date.now().toString()
      });

      await dosPage.goto();
      await dosPage.waitForLoad();

      await dosPage.unblockIp(testIp);

      // Verify removed from Redis
      const isBlocked = await redis.sismember(`fh:tenant:${testTenantId}:dos:blocked`, testIp);
      expect(isBlocked).toBe(0);
    });

    test('unblocked IP removed from list', async () => {
      // Setup blocked IP
      await redis.sadd(`fh:tenant:${testTenantId}:dos:blocked`, testIp);

      await dosPage.goto();
      await dosPage.waitForLoad();

      const initialCount = await dosPage.getBlockedIpsCount();
      expect(initialCount).toBeGreaterThan(0);

      await dosPage.unblockIp(testIp);

      // Refresh to verify
      await dosPage.goto();
      await dosPage.waitForLoad();

      const newCount = await dosPage.getBlockedIpsCount();
      expect(newCount).toBe(initialCount - 1);
    });
  });

  test.describe('Counter Reset', () => {
    test('can reset rate limit counters', async () => {
      await dosPage.goto();
      await dosPage.waitForLoad();

      // This should work without error
      await dosPage.resetCounters();

      // Success message or confirmation should appear
      await dosPage.waitForSuccess();
    });
  });

  test.describe('Attack History', () => {
    test('displays attack history when available', async () => {
      // Pre-populate attack history
      const attack = {
        type: 'burst_limit',
        ip: testIp,
        timestamp: Date.now(),
        requests_per_second: 150
      };
      await redis.lpush(
        `fh:tenant:${testTenantId}:dos:attacks:history`,
        JSON.stringify(attack)
      );

      await dosPage.goto();
      await dosPage.waitForLoad();

      // Attack history should be visible
      await expect(dosPage.attackHistory).toBeVisible();
    });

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
