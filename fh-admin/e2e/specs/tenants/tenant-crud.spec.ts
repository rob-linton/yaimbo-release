import { test, expect } from '@playwright/test';
import { TenantsPage } from '../../pages/tenants.page';
import { LoginPage } from '../../pages/login.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials } from '../../fixtures/test-data';
import { mockPortalAuth } from '../../fixtures/api-mocks';

test.describe('Tenant CRUD Operations', () => {
  let redis: RedisHelper;
  let tenantsPage: TenantsPage;
  let loginPage: LoginPage;
  let testTenantId: string;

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
    tenantsPage = new TenantsPage(page);
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('e2e');

    // Mock portal auth for super admin login
    await mockPortalAuth(page, { email: superAdminCredentials.email });

    // Login as super admin
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    // Cleanup test tenant if created
    try {
      await redis.cleanupTenant(testTenantId);
    } catch {
      // Tenant may not exist
    }
  });

  test.describe('List Tenants', () => {
    test('displays tenant list for super admin', async ({ page }) => {
      await tenantsPage.goto();
      await tenantsPage.waitForList();

      // Should see the tenants table or list
      await expect(tenantsPage.tenantTable).toBeVisible();
    });

    test('search filters tenants', async ({ page }) => {
      // Create a specific tenant to search for
      await redis.setupTestTenant('searchable-tenant', 'pass123');

      await tenantsPage.goto();
      await tenantsPage.waitForList();

      // Search for specific tenant
      await tenantsPage.search('searchable');

      // Should find the tenant
      await tenantsPage.assertTenantInList('searchable-tenant');

      // Cleanup
      await redis.cleanupTenant('searchable-tenant');
    });

    test('empty search shows all tenants', async ({ page }) => {
      await tenantsPage.goto();
      await tenantsPage.waitForList();

      // Get initial count
      const initialCount = await tenantsPage.getTenantCount();

      // Search for something
      await tenantsPage.search('xyz123');

      // Clear search
      await tenantsPage.search('');

      // Should show all tenants again
      const finalCount = await tenantsPage.getTenantCount();
      expect(finalCount).toBeGreaterThanOrEqual(initialCount);
    });
  });

  test.describe('Create Tenant', () => {
    test('creates tenant with valid data', async ({ page }) => {
      await tenantsPage.goto();
      await tenantsPage.clickCreate();

      await tenantsPage.createTenant({
        id: testTenantId,
        password: 'SecurePassword123',
        email: 'test@example.com',
        companyName: 'Test Company',
      });

      await tenantsPage.waitForSuccess();

      // Verify tenant was created
      await tenantsPage.goto();
      await tenantsPage.waitForList();
      await tenantsPage.assertTenantInList(testTenantId);
    });

    test('validates tenant ID format', async ({ page }) => {
      await tenantsPage.gotoCreate();

      // Try to create with invalid ID (uppercase)
      await tenantsPage.createTenant({
        id: 'INVALID-TENANT',
        password: 'password123',
      });

      // Should show validation error
      await tenantsPage.waitForError();
      const errorMessage = await tenantsPage.getErrorMessage();
      expect(errorMessage.toLowerCase()).toContain('lowercase');
    });

    test('validates tenant ID uniqueness', async ({ page }) => {
      // Create a tenant first
      await redis.setupTestTenant(testTenantId, 'pass123');

      await tenantsPage.gotoCreate();

      // Try to create with same ID
      await tenantsPage.createTenant({
        id: testTenantId,
        password: 'password123',
      });

      // Should show error about existing tenant
      await tenantsPage.waitForError();
    });

    test('validates password requirements', async ({ page }) => {
      await tenantsPage.gotoCreate();

      // Try to create with weak password
      await tenantsPage.createTenant({
        id: testTenantId,
        password: '123', // Too short
      });

      // Should show validation error or remain on form
      const stillOnCreate = page.url().includes('/create');
      expect(stillOnCreate).toBeTruthy();
    });
  });

  test.describe('View Tenant', () => {
    test.beforeEach(async () => {
      await redis.setupTestTenant(testTenantId, 'password123', {
        email: 'tenant@example.com',
        companyName: 'Test Corp',
      });
    });

    test('displays tenant details', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      // Should show tenant information
      await expect(tenantsPage.tenantTitle).toContainText(testTenantId);
    });

    test('shows tenant tabs', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      // Should have various tabs
      await expect(tenantsPage.overviewTab.or(page.locator('text=Overview'))).toBeVisible();
    });

    test('navigates to tenant from list', async ({ page }) => {
      await tenantsPage.goto();
      await tenantsPage.waitForList();

      await tenantsPage.clickTenant(testTenantId);

      await tenantsPage.assertOnDetailPage(testTenantId);
    });
  });

  test.describe('Update Tenant', () => {
    test.beforeEach(async () => {
      await redis.setupTestTenant(testTenantId, 'password123');
    });

    test('updates tenant metadata', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      // Click edit or settings tab
      const editButton = tenantsPage.editButton.or(tenantsPage.settingsTab);
      await editButton.click();

      // Update some field (e.g., company name)
      const companyInput = page.locator('input[name="company_name"], [data-testid="company-name-input"]');
      if (await companyInput.isVisible()) {
        await companyInput.fill('Updated Company Name');

        // Save
        await tenantsPage.submitButton.click();
        await tenantsPage.waitForSuccess();
      }
    });

    test('enables/disables tenant', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      // Find and toggle enabled status
      const enableToggle = tenantsPage.enabledToggle.or(
        page.locator('input[type="checkbox"]').first()
      );

      if (await enableToggle.isVisible()) {
        const wasChecked = await enableToggle.isChecked();
        await enableToggle.click();

        // Verify toggle changed
        const isChecked = await enableToggle.isChecked();
        expect(isChecked).not.toBe(wasChecked);
      }
    });
  });

  test.describe('Delete Tenant', () => {
    test.beforeEach(async () => {
      await redis.setupTestTenant(testTenantId, 'password123');
    });

    test('deletes tenant with confirmation', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      await tenantsPage.deleteTenant();

      await tenantsPage.waitForSuccess();

      // Should be redirected to tenant list
      await expect(page).toHaveURL('/tenants');

      // Tenant should not be in list
      await tenantsPage.waitForList();
      await tenantsPage.assertTenantNotInList(testTenantId);
    });

    test('cancel delete keeps tenant', async ({ page }) => {
      await tenantsPage.gotoDetail(testTenantId);

      // Start delete process
      await tenantsPage.deleteButton.click();

      // Wait for confirm dialog
      await tenantsPage.confirmDialog.waitFor({ state: 'visible' });

      // Cancel
      await tenantsPage.cancelDialogButton.click();

      // Should still be on detail page
      await tenantsPage.assertOnDetailPage(testTenantId);
    });
  });

  test.describe('Access Control', () => {
    test('tenant user cannot access other tenants', async ({ page }) => {
      // Create two tenants
      await redis.setupTestTenant('tenant-a', 'passA');
      await redis.setupTestTenant('tenant-b', 'passB');

      // Logout super admin
      await page.goto('/');
      const logoutButton = page.locator('button:has-text("Logout"), [data-testid="logout-button"]');
      if (await logoutButton.isVisible()) {
        await logoutButton.click();
      }

      // Login as tenant-a
      await loginPage.goto();
      await loginPage.loginAsTenant('tenant-a', 'passA');
      await loginPage.waitForLoginSuccess();

      // Try to access tenant-b
      await page.goto('/tenants/tenant-b');

      // Should be redirected or show error
      const hasAccess = page.url().includes('tenant-b') &&
                        !await page.locator('text=forbidden, text=unauthorized, text=denied').isVisible();

      expect(hasAccess).toBeFalsy();

      // Cleanup
      await redis.cleanupTenant('tenant-a');
      await redis.cleanupTenant('tenant-b');
    });

    test('tenant cannot see tenant list', async ({ page }) => {
      await redis.setupTestTenant('regular-tenant', 'pass123');

      // Logout super admin
      await page.goto('/');
      const logoutButton = page.locator('button:has-text("Logout"), [data-testid="logout-button"]');
      if (await logoutButton.isVisible()) {
        await logoutButton.click();
      }

      // Login as regular tenant
      await loginPage.goto();
      await loginPage.loginAsTenant('regular-tenant', 'pass123');
      await loginPage.waitForLoginSuccess();

      // Try to access tenant list
      await page.goto('/tenants');

      // Should not see full tenant list or be redirected
      const hasTenantList = await tenantsPage.tenantTable.isVisible().catch(() => false);

      // Either no list visible or only their own tenant
      if (hasTenantList) {
        const count = await tenantsPage.getTenantCount();
        expect(count).toBeLessThanOrEqual(1);
      }

      // Cleanup
      await redis.cleanupTenant('regular-tenant');
    });
  });
});
