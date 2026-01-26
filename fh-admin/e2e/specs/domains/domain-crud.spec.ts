import { test, expect } from '@playwright/test';
import { DomainsPage } from '../../pages/domains.page';
import { LoginPage } from '../../pages/login.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials } from '../../fixtures/test-data';
import { mockPortalAuth, mockDnsCheck, mockDomainVerification, mockAcmeCert } from '../../fixtures/api-mocks';

test.describe('Domain CRUD Operations', () => {
  let redis: RedisHelper;
  let domainsPage: DomainsPage;
  let loginPage: LoginPage;
  let testTenantId: string;
  let testDomain: string;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupSuperAdmin(superAdminCredentials.email);
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    domainsPage = new DomainsPage(page);
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('domain-test');
    testDomain = `${testTenantId}.example.com`;

    // Setup test tenant
    await redis.setupTestTenant(testTenantId, 'pass123');

    // Mock portal auth and external services
    await mockPortalAuth(page, { email: superAdminCredentials.email });
    await mockDnsCheck(page, { configured: true });
    await mockDomainVerification(page, { verified: true });
    await mockAcmeCert(page, { status: 'active' });

    // Login as super admin
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    // Cleanup
    try {
      await redis.cleanupDomain(testDomain, testTenantId);
      await redis.cleanupTenant(testTenantId);
    } catch {
      // May not exist
    }
  });

  test.describe('List Domains', () => {
    test('displays domain list', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      // Should see domains table or empty state
      const hasTable = await domainsPage.domainTable.isVisible();
      const hasEmptyState = await domainsPage.emptyState.isVisible();

      expect(hasTable || hasEmptyState).toBeTruthy();
    });

    test('search filters domains', async ({ page }) => {
      // Create a domain to search for
      await redis.setupTestDomain(testDomain, testTenantId);

      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.search(testTenantId);

      await domainsPage.assertDomainInList(testDomain);
    });
  });

  test.describe('Add Domain', () => {
    test('adds domain to tenant', async ({ page }) => {
      await domainsPage.goto();

      await domainsPage.addDomain(testDomain, testTenantId);

      await domainsPage.waitForSuccess();

      // Verify domain appears in list
      await domainsPage.goto();
      await domainsPage.waitForList();
      await domainsPage.assertDomainInList(testDomain);
    });

    test('validates domain format', async ({ page }) => {
      await domainsPage.goto();

      // Try to add invalid domain
      await domainsPage.addDomain('not a valid domain!', testTenantId);

      // Should show error
      await domainsPage.waitForError();
    });

    test('prevents duplicate domains', async ({ page }) => {
      // First, add the domain
      await redis.setupTestDomain(testDomain, testTenantId);

      await domainsPage.goto();

      // Try to add same domain again
      await domainsPage.addDomain(testDomain, testTenantId);

      // Should show error about existing domain
      await domainsPage.waitForError();
    });
  });

  test.describe('Domain Verification', () => {
    test.beforeEach(async () => {
      await redis.setupTestDomain(testDomain, testTenantId, { verified: false });
    });

    test('initiates DNS verification', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.initiateDnsVerification(testDomain);

      // Should show DNS instructions
      await expect(domainsPage.dnsInstructions).toBeVisible();
    });

    test('shows verification token', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.initiateDnsVerification(testDomain);

      // Should display a token
      await expect(domainsPage.dnsToken).toBeVisible();
    });

    test('verifies domain when DNS is configured', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.initiateDnsVerification(testDomain);
      await domainsPage.checkDnsStatus();

      // Should show success or verified badge
      await domainsPage.waitForSuccess();
    });

    test('shows error when DNS is not configured', async ({ page }) => {
      // Mock DNS as not configured
      await mockDnsCheck(page, { configured: false });
      await mockDomainVerification(page, { verified: false });

      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.initiateDnsVerification(testDomain);
      await domainsPage.checkDnsStatus();

      // Should show error or instructions
      const hasError = await domainsPage.errorMessage.isVisible().catch(() => false);
      const hasInstructions = await domainsPage.dnsInstructions.isVisible().catch(() => false);

      expect(hasError || hasInstructions).toBeTruthy();
    });
  });

  test.describe('TLS Configuration', () => {
    test.beforeEach(async () => {
      await redis.setupTestDomain(testDomain, testTenantId, { verified: true });
    });

    test('requests ACME certificate for verified domain', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      // Click configure on the domain row
      const row = domainsPage.getDomainRow(testDomain);
      await row.locator('button:has-text("Configure"), button:has-text("TLS")').click();

      // Request certificate
      await domainsPage.requestCertButton.click();

      // Should show success
      await domainsPage.waitForSuccess();
    });

    test('shows certificate status', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      // Domain with TLS should show status badge
      const row = domainsPage.getDomainRow(testDomain);
      const statusBadge = row.locator('.badge, .chip');

      // Should have some status indicator
      const badgeCount = await statusBadge.count();
      expect(badgeCount).toBeGreaterThan(0);
    });
  });

  test.describe('Delete Domain', () => {
    test.beforeEach(async () => {
      await redis.setupTestDomain(testDomain, testTenantId);
    });

    test('deletes domain with confirmation', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      await domainsPage.deleteDomain(testDomain);

      await domainsPage.waitForSuccess();

      // Domain should be removed from list
      await domainsPage.waitForList();
      await domainsPage.assertDomainNotInList(testDomain);
    });

    test('cancel delete keeps domain', async ({ page }) => {
      await domainsPage.goto();
      await domainsPage.waitForList();

      // Start delete
      const row = domainsPage.getDomainRow(testDomain);
      await row.locator('[data-testid="domain-delete-button"], button:has-text("Delete")').click();

      // Wait for dialog
      await domainsPage.confirmDialog.waitFor({ state: 'visible' });

      // Cancel
      const cancelButton = page.locator('button:has-text("Cancel"), button:has-text("No")');
      await cancelButton.click();

      // Domain should still be in list
      await domainsPage.assertDomainInList(testDomain);
    });
  });

  test.describe('Domain Transfer', () => {
    test('transfers domain to another tenant', async ({ page }) => {
      const otherTenantId = generateTenantId('transfer-target');
      await redis.setupTestTenant(otherTenantId, 'pass123');
      await redis.setupTestDomain(testDomain, testTenantId, { verified: true });

      await domainsPage.goto();
      await domainsPage.waitForList();

      // Find transfer option
      const row = domainsPage.getDomainRow(testDomain);
      const transferButton = row.locator('button:has-text("Transfer")');

      if (await transferButton.isVisible()) {
        await transferButton.click();

        // Select target tenant
        const targetSelect = page.locator('select, [role="combobox"]').filter({ hasText: /tenant/i });
        await targetSelect.selectOption(otherTenantId);

        // Confirm transfer
        await page.locator('button:has-text("Confirm"), button:has-text("Transfer")').click();

        await domainsPage.waitForSuccess();
      }

      // Cleanup
      await redis.cleanupTenant(otherTenantId);
    });
  });

  test.describe('Access Control', () => {
    test('tenant can only see their own domains', async ({ page }) => {
      // Create domains for different tenants
      const otherTenant = generateTenantId('other');
      const otherDomain = `${otherTenant}.example.com`;

      await redis.setupTestTenant(otherTenant, 'pass123');
      await redis.setupTestDomain(testDomain, testTenantId);
      await redis.setupTestDomain(otherDomain, otherTenant);

      // Logout super admin
      await page.goto('/');
      const logoutButton = page.locator('button:has-text("Logout"), [data-testid="logout-button"]');
      if (await logoutButton.isVisible()) {
        await logoutButton.click();
      }

      // Login as test tenant
      await loginPage.goto();
      await loginPage.loginAsTenant(testTenantId, 'pass123');
      await loginPage.waitForLoginSuccess();

      // Go to domains
      await domainsPage.goto();
      await domainsPage.waitForList();

      // Should see own domain
      await domainsPage.assertDomainInList(testDomain);

      // Should NOT see other tenant's domain
      await domainsPage.assertDomainNotInList(otherDomain);

      // Cleanup
      await redis.cleanupDomain(otherDomain, otherTenant);
      await redis.cleanupTenant(otherTenant);
    });
  });
});
