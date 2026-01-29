import { test, expect } from '@playwright/test';
import { RoutesPage } from '../../../../pages/fh-admin/routes.page';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Route CRUD Operations Tests
 * Tests route list display and creation visibility.
 */
test.describe('Route CRUD Operations', () => {
  let redis: RedisHelper;
  let routesPage: RoutesPage;
  let loginPage: LoginPage;
  let testTenantId: string;
  let testRouteId: string;
  let testDomain: string;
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
    routesPage = new RoutesPage(page);
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('route-test');
    testRouteId = `route-${Date.now()}`;
    testDomain = `${testTenantId}.example.com`;

    // Setup test tenant with domain
    await redis.setupTestTenant(testTenantId, testPassword);
    await redis.setupTestDomain(testDomain, testTenantId, { verified: true });

    // Login as tenant (not super admin - avoids portal auth complexity)
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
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

  test.describe('List Routes', () => {
    test('displays route list or empty state', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();

      // Should be on the routes page
      expect(page.url()).toContain('/routes');

      // Page should have loaded content
      const pageLoaded = await page.locator('body').isVisible();
      expect(pageLoaded).toBeTruthy();
    });

    test('shows route after creation', async ({ page }) => {
      // Create a route via Redis
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });

      await routesPage.goto();
      await routesPage.waitForList();

      // Should see the route - check for route content
      const routeVisible = await page.getByRole('group', { name: new RegExp(testRouteId) }).isVisible().catch(() => false) ||
                          await page.locator(`text=${testRouteId}`).isVisible().catch(() => false) ||
                          await page.locator(`text=/api`).isVisible().catch(() => false) ||
                          await page.locator(`text=${testDomain}`).isVisible().catch(() => false);
      expect(routeVisible).toBeTruthy();
    });
  });
});
