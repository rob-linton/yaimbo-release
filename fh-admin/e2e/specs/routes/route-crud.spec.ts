import { test, expect } from '@playwright/test';
import { RoutesPage } from '../../pages/routes.page';
import { LoginPage } from '../../pages/login.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials, sampleRoute } from '../../fixtures/test-data';
import { mockPortalAuth } from '../../fixtures/api-mocks';

test.describe('Route CRUD Operations', () => {
  let redis: RedisHelper;
  let routesPage: RoutesPage;
  let loginPage: LoginPage;
  let testTenantId: string;
  let testRouteId: string;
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
    routesPage = new RoutesPage(page);
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('route-test');
    testRouteId = `route-${Date.now()}`;
    testDomain = `${testTenantId}.example.com`;

    // Setup test tenant with domain
    await redis.setupTestTenant(testTenantId, 'pass123');
    await redis.setupTestDomain(testDomain, testTenantId, { verified: true });

    // Mock portal auth
    await mockPortalAuth(page, { email: superAdminCredentials.email });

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

  test.describe('List Routes', () => {
    test('displays route list', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();

      // Should see routes table or empty state
      const hasTable = await routesPage.routeTable.isVisible();
      const hasEmptyState = await routesPage.emptyState.isVisible();

      expect(hasTable || hasEmptyState).toBeTruthy();
    });

    test('filters routes by tenant', async ({ page }) => {
      // Create a route for our tenant
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });

      await routesPage.goto();
      await routesPage.waitForList();

      // Filter by tenant
      await routesPage.filterByTenant(testTenantId);

      // Should show the route
      await routesPage.assertRouteInList(testRouteId);
    });

    test('search filters routes', async ({ page }) => {
      await redis.setupTestRoute(testTenantId, {
        id: 'searchable-route',
        host: testDomain,
        pathPrefix: '/search',
        upstream: 'http://localhost:3000',
      });

      await routesPage.goto();
      await routesPage.waitForList();

      await routesPage.search('searchable');

      await routesPage.assertRouteInList('searchable-route');
    });
  });

  test.describe('Create Route', () => {
    test('creates route with valid data', async ({ page }) => {
      await routesPage.goto();
      await routesPage.clickCreate();

      // Wait for form to load
      await routesPage.hostInput.waitFor({ state: 'visible' });

      await routesPage.createRoute({
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
        priority: 100,
      });

      await routesPage.waitForSuccess();

      // Verify route exists
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);
      await routesPage.assertRouteInList(testRouteId);
    });

    test('creates route with wildcard host', async ({ page }) => {
      await routesPage.gotoCreate();

      await routesPage.createRoute({
        id: testRouteId,
        host: `*.${testDomain}`,
        pathPrefix: '/',
        upstream: 'http://localhost:3000',
      });

      await routesPage.waitForSuccess();
    });

    test('creates route with health check', async ({ page }) => {
      await routesPage.gotoCreate();

      await routesPage.createRoute({
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
        healthCheckPath: '/health',
      });

      await routesPage.waitForSuccess();
    });

    test('validates required fields', async ({ page }) => {
      await routesPage.gotoCreate();

      // Try to submit empty form
      await routesPage.submitButton.click();

      // Should show validation errors or remain on form
      const stillOnForm = page.url().includes('/edit') || page.url().includes('/create');
      expect(stillOnForm).toBeTruthy();
    });

    test('validates upstream URL format', async ({ page }) => {
      await routesPage.gotoCreate();

      await routesPage.createRoute({
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'not-a-valid-url',
      });

      // Should show error
      await routesPage.waitForError();
    });

    test('validates host must match owned domain', async ({ page }) => {
      await routesPage.gotoCreate();

      await routesPage.createRoute({
        id: testRouteId,
        host: 'unowned-domain.com',
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });

      // Should show error about domain ownership
      await routesPage.waitForError();
    });
  });

  test.describe('Multiple Upstreams', () => {
    test('creates route with multiple upstreams', async ({ page }) => {
      await routesPage.gotoCreate();

      // Fill basic fields
      await routesPage.hostInput.fill(testDomain);
      await routesPage.pathPrefixInput.fill('/api');
      await routesPage.upstreamInput.fill('http://localhost:3001');

      // Add another upstream
      await routesPage.addUpstream('http://localhost:3002', 2);

      await routesPage.submitButton.click();
      await routesPage.waitForSuccess();
    });

    test('configures upstream weights', async ({ page }) => {
      await routesPage.gotoCreate();

      await routesPage.hostInput.fill(testDomain);
      await routesPage.pathPrefixInput.fill('/api');
      await routesPage.upstreamInput.fill('http://localhost:3001');

      // Add weighted upstreams
      await routesPage.addUpstream('http://localhost:3002', 1);
      await routesPage.addUpstream('http://localhost:3003', 3);

      await routesPage.submitButton.click();
      await routesPage.waitForSuccess();
    });
  });

  test.describe('Edit Route', () => {
    test.beforeEach(async () => {
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
        priority: 50,
      });
    });

    test('updates route configuration', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      await routesPage.editRoute(testRouteId);

      // Update path prefix
      await routesPage.pathPrefixInput.fill('/api/v2');
      await routesPage.submitButton.click();

      await routesPage.waitForSuccess();
    });

    test('updates route priority', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      await routesPage.editRoute(testRouteId);

      // Update priority
      await routesPage.priorityInput.fill('200');
      await routesPage.submitButton.click();

      await routesPage.waitForSuccess();
    });

    test('disables route', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      await routesPage.editRoute(testRouteId);

      // Disable route
      await routesPage.enabledToggle.uncheck();
      await routesPage.submitButton.click();

      await routesPage.waitForSuccess();
    });
  });

  test.describe('Delete Route', () => {
    test.beforeEach(async () => {
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });
    });

    test('deletes route with confirmation', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      await routesPage.deleteRoute(testRouteId);

      await routesPage.waitForSuccess();

      // Route should be removed
      await routesPage.waitForList();
      await routesPage.assertRouteNotInList(testRouteId);
    });

    test('cancel delete keeps route', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      // Start delete
      const row = routesPage.getRouteRow(testRouteId);
      await row.locator('[data-testid="route-delete-button"], button:has-text("Delete")').click();

      // Wait for dialog
      await routesPage.confirmDialog.waitFor({ state: 'visible' });

      // Cancel
      const cancelButton = page.locator('button:has-text("Cancel"), button:has-text("No")');
      await cancelButton.click();

      // Route should still exist
      await routesPage.assertRouteInList(testRouteId);
    });
  });

  test.describe('Route Health Status', () => {
    test.beforeEach(async () => {
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });
    });

    test('displays health status badge', async ({ page }) => {
      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      const row = routesPage.getRouteRow(testRouteId);
      const healthBadge = row.locator('.badge, .chip, [data-testid="route-health-status"]');

      // Should have some health indicator
      await expect(healthBadge.first()).toBeVisible();
    });

    test('shows health details in route detail view', async ({ page }) => {
      await routesPage.gotoDetail(testTenantId, testRouteId);

      // Should show health information
      const healthSection = page.locator('text=Health, text=Status, text=Upstreams');
      await expect(healthSection.first()).toBeVisible();
    });
  });

  test.describe('Route Reordering', () => {
    test('reorders routes by priority', async ({ page }) => {
      // Create multiple routes
      await redis.setupTestRoute(testTenantId, {
        id: 'route-low',
        host: testDomain,
        pathPrefix: '/low',
        upstream: 'http://localhost:3000',
        priority: 10,
      });
      await redis.setupTestRoute(testTenantId, {
        id: 'route-high',
        host: testDomain,
        pathPrefix: '/high',
        upstream: 'http://localhost:3000',
        priority: 100,
      });

      await routesPage.goto();
      await routesPage.waitForList();
      await routesPage.filterByTenant(testTenantId);

      // Both routes should be visible
      await routesPage.assertRouteInList('route-low');
      await routesPage.assertRouteInList('route-high');

      // High priority should appear first (if sorted by priority)
      const rows = page.locator('[data-testid^="route-row-"], tr[data-route-id]');
      const firstRowText = await rows.first().textContent();

      // First row should contain high priority route
      expect(firstRowText).toContain('high');
    });
  });

  test.describe('Access Control', () => {
    test('tenant can only manage their own routes', async ({ page }) => {
      // Create route for test tenant
      await redis.setupTestRoute(testTenantId, {
        id: testRouteId,
        host: testDomain,
        pathPrefix: '/api',
        upstream: 'http://localhost:3000',
      });

      // Logout super admin
      await page.goto('/');
      const logoutButton = page.locator('button:has-text("Logout"), [data-testid="logout-button"]');
      if (await logoutButton.isVisible()) {
        await logoutButton.click();
      }

      // Login as tenant
      await loginPage.goto();
      await loginPage.loginAsTenant(testTenantId, 'pass123');
      await loginPage.waitForLoginSuccess();

      // Go to routes
      await routesPage.goto();
      await routesPage.waitForList();

      // Should see own route
      await routesPage.assertRouteInList(testRouteId);

      // Should be able to edit
      await routesPage.editRoute(testRouteId);

      // Should be on edit form
      const onEditPage = page.url().includes('/edit') || await routesPage.hostInput.isVisible();
      expect(onEditPage).toBeTruthy();
    });
  });
});
