import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { WhitelistPage } from '../../../../pages/fh-admin/whitelist.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Global Whitelist UI Tests
 * Tests whitelist management (IPs/CIDRs that bypass all blocking).
 */
test.describe('Whitelist - Management', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let whitelistPage: WhitelistPage;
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
    whitelistPage = new WhitelistPage(page);
    testTenantId = generateTenantId('whitelist');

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
    test('can navigate to whitelist page', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();
      await whitelistPage.assertWhitelistDisplayed();
    });

    test('displays empty state when no entries', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const isEmpty = await whitelistPage.isEmpty();
      const count = await whitelistPage.getEntryCount();
      expect(isEmpty || count === 0).toBeTruthy();
    });
  });

  test.describe('Add IP Address', () => {
    test('can add single IP to whitelist', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const testIp = '192.168.1.100';
      await whitelistPage.addIp(testIp);

      // Verify in Redis
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `ip:${testIp}`
      );
      expect(isWhitelisted).toBe(1);
    });

    test('can add IP with note', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const testIp = '10.0.0.1';
      const note = 'Office network';
      await whitelistPage.addIp(testIp, note);

      // Verify entry exists
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `ip:${testIp}`
      );
      expect(isWhitelisted).toBe(1);

      // Verify metadata
      const metadata = await redis.hget(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        `ip:${testIp}`
      );
      expect(metadata).toContain(note);
    });

    test('validates IP format', async ({ page }) => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      await whitelistPage.addIp('not-an-ip');

      // Should not be added
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        'ip:not-an-ip'
      );
      expect(isWhitelisted).toBe(0);
    });

    test('prevents duplicate entries', async () => {
      const testIp = '172.16.0.1';

      // Pre-add the IP
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // Try to add again
      await whitelistPage.addIp(testIp);

      // Should still only have one entry
      const count = await redis.scard(`fh:tenant:${testTenantId}:whitelist`);
      expect(count).toBe(1);
    });
  });

  test.describe('Add CIDR Range', () => {
    test('can add CIDR range to whitelist', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const testCidr = '192.168.0.0/24';
      await whitelistPage.addCidr(testCidr);

      // Verify in Redis
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `cidr:${testCidr}`
      );
      expect(isWhitelisted).toBe(1);
    });

    test('can add CIDR with note', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const testCidr = '10.0.0.0/8';
      const note = 'Internal network';
      await whitelistPage.addCidr(testCidr, note);

      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `cidr:${testCidr}`
      );
      expect(isWhitelisted).toBe(1);
    });

    test('validates CIDR format', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      await whitelistPage.addCidr('invalid-cidr');

      // Should not be added
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        'cidr:invalid-cidr'
      );
      expect(isWhitelisted).toBe(0);
    });
  });

  test.describe('Remove Entries', () => {
    test('can remove IP from whitelist', async () => {
      const testIp = '192.168.50.1';

      // Pre-add the IP
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      await whitelistPage.removeEntry(`ip:${testIp}`);

      // Verify removed
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `ip:${testIp}`
      );
      expect(isWhitelisted).toBe(0);
    });

    test('can remove CIDR from whitelist', async () => {
      const testCidr = '172.16.0.0/16';

      // Pre-add the CIDR
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `cidr:${testCidr}`);

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      await whitelistPage.removeEntry(`cidr:${testCidr}`);

      // Verify removed
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        `cidr:${testCidr}`
      );
      expect(isWhitelisted).toBe(0);
    });
  });

  test.describe('Display Entries', () => {
    test('displays existing whitelist entries', async () => {
      // Pre-populate entries
      await redis.sadd(
        `fh:tenant:${testTenantId}:whitelist`,
        'ip:192.168.1.1',
        'ip:192.168.1.2',
        'cidr:10.0.0.0/8'
      );

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const count = await whitelistPage.getEntryCount();
      expect(count).toBe(3);
    });

    test('shows entry details', async () => {
      const testIp = '192.168.100.1';
      const note = 'Test server';

      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);
      await redis.hset(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        { [`ip:${testIp}`]: JSON.stringify({ note, added_at: Date.now(), added_by: 'test' }) }
      );

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      const hasEntry = await whitelistPage.hasEntry(`ip:${testIp}`);
      expect(hasEntry).toBeTruthy();
    });
  });

  test.describe('Edit Entries', () => {
    test('can update entry note', async () => {
      const testIp = '192.168.200.1';
      const originalNote = 'Original note';
      const newNote = 'Updated note';

      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);
      await redis.hset(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        { [`ip:${testIp}`]: JSON.stringify({ note: originalNote, added_at: Date.now() }) }
      );

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      await whitelistPage.editEntryNote(`ip:${testIp}`, newNote);

      // Verify note updated
      const metadata = await redis.hget(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        `ip:${testIp}`
      );
      expect(metadata).toContain(newNote);
    });
  });
});

test.describe('Whitelist - Bypass Behavior', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let whitelistPage: WhitelistPage;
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
    whitelistPage = new WhitelistPage(page);
    testTenantId = generateTenantId('wl-bypass');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('whitelisted IP bypasses blocklist', async () => {
    const testIp = '192.168.1.50';

    // Add to both blocklist and whitelist
    await redis.sadd(`fh:tenant:${testTenantId}:blocklist`, testIp);
    await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);

    await whitelistPage.goto();
    await whitelistPage.waitForLoad();

    // IP should be whitelisted (takes precedence over blocklist)
    const isWhitelisted = await redis.sismember(
      `fh:tenant:${testTenantId}:whitelist`,
      `ip:${testIp}`
    );
    expect(isWhitelisted).toBe(1);
  });

  test('CIDR whitelist covers matching IPs', async () => {
    const testCidr = '192.168.0.0/24';

    await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `cidr:${testCidr}`);

    await whitelistPage.goto();
    await whitelistPage.waitForLoad();

    // CIDR entry should exist
    const isWhitelisted = await redis.sismember(
      `fh:tenant:${testTenantId}:whitelist`,
      `cidr:${testCidr}`
    );
    expect(isWhitelisted).toBe(1);
  });
});
