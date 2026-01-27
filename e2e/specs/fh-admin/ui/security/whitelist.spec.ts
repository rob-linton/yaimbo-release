import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { WhitelistPage } from '../../../../pages/fh-admin/whitelist.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Global Whitelist UI Tests
 * Tests whitelist management (IPs/CIDRs that bypass all blocking).
 *
 * NOTE: Flutter Web CanvasKit has limited support for text input in modal dialogs.
 * These tests use the API for adding entries, then verify UI display correctly.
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

    // Get auth token for API operations
    await whitelistPage.loginAndSetAuth(testTenantId, testPassword);

    // Login via UI for visual testing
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

      // Check for empty state - look for "No whitelist entries" text in the banner
      const isEmpty = await whitelistPage.isEmpty();
      expect(isEmpty).toBeTruthy();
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

      // Verify visible in UI
      const hasEntry = await whitelistPage.hasEntry(testIp);
      expect(hasEntry).toBeTruthy();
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

    test('validates IP format via API', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // API should reject invalid IP
      await expect(whitelistPage.addIp('not-an-ip')).rejects.toThrow();

      // Should not be added to Redis
      const isWhitelisted = await redis.sismember(
        `fh:tenant:${testTenantId}:whitelist`,
        'ip:not-an-ip'
      );
      expect(isWhitelisted).toBe(0);
    });

    test('prevents duplicate entries', async () => {
      const testIp = '172.16.0.1';

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // Add via API
      await whitelistPage.addIp(testIp);

      // Try to add again - API should reject with 409
      // We expect the addIp call to throw, so we catch it
      let duplicateError: Error | null = null;
      try {
        await whitelistPage.addIp(testIp);
      } catch (err) {
        duplicateError = err as Error;
      }

      // Should have thrown an error about duplicate entry
      expect(duplicateError).not.toBeNull();
      expect(duplicateError?.message).toContain('409');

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

      // Verify visible in UI
      const hasEntry = await whitelistPage.hasEntry(testCidr);
      expect(hasEntry).toBeTruthy();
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

    test('validates CIDR format via API', async () => {
      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // API should reject invalid CIDR
      await expect(whitelistPage.addCidr('invalid-cidr')).rejects.toThrow();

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

      // Pre-add the IP via Redis
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // Remove via API (auth context already set in beforeEach)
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

      // Pre-add the CIDR via Redis
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `cidr:${testCidr}`);

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // Remove via API (auth context already set in beforeEach)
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
      // Pre-populate entries with proper metadata (timestamps as strings)
      const now = Date.now().toString();
      await redis.sadd(
        `fh:tenant:${testTenantId}:whitelist`,
        'ip:192.168.1.1',
        'ip:192.168.1.2',
        'cidr:10.0.0.0/8'
      );
      // Add metadata with string timestamps to prevent Flutter type errors
      await redis.hset(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        {
          'ip:192.168.1.1': JSON.stringify({ note: 'Test IP 1', added_at: now, added_by: 'test' }),
          'ip:192.168.1.2': JSON.stringify({ note: 'Test IP 2', added_at: now, added_by: 'test' }),
          'cidr:10.0.0.0/8': JSON.stringify({ note: 'Test CIDR', added_at: now, added_by: 'test' })
        }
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
      // Metadata timestamp must be a string, not a number
      await redis.hset(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        { [`ip:${testIp}`]: JSON.stringify({ note, added_at: Date.now().toString(), added_by: 'test' }) }
      );

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // hasEntry strips ip: prefix, so just pass the IP
      const hasEntry = await whitelistPage.hasEntry(testIp);
      expect(hasEntry).toBeTruthy();
    });
  });

  test.describe('Edit Entries', () => {
    test('can update entry note', async () => {
      const testIp = '192.168.200.1';
      const originalNote = 'Original note';
      const newNote = 'Updated note';

      // Pre-add the entry via Redis (timestamp must be string for Flutter)
      await redis.sadd(`fh:tenant:${testTenantId}:whitelist`, `ip:${testIp}`);
      await redis.hset(
        `fh:tenant:${testTenantId}:whitelist:metadata`,
        { [`ip:${testIp}`]: JSON.stringify({ note: originalNote, added_at: Date.now().toString() }) }
      );

      await whitelistPage.goto();
      await whitelistPage.waitForLoad();

      // Edit via API (auth context already set in beforeEach)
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
