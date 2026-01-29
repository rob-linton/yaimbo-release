import { test, expect } from '@playwright/test';
import { RedisHelper } from '../../../../helpers/redis.helper';

/**
 * Smoke tests - Critical path tests that must pass for deployment.
 * These tests verify basic system functionality without complex setup.
 */

// API base URL (backend server, not Flutter dev server)
const API_BASE = process.env.FH_ADMIN_URL || 'http://localhost:8888';

test.describe('Smoke Tests @smoke', () => {
  let redis: RedisHelper;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test('API status endpoint returns OK', async ({ request }) => {
    // Use absolute URL for API backend (may be different port than UI)
    const response = await request.get(`${API_BASE}/api/status`);

    expect(response.status()).toBe(200);

    const body = await response.json();
    expect(body.status).toBe('ok');
    expect(body.redis).toBe(true);
  });

  test('Login page loads successfully', async ({ page }) => {
    await page.goto('/login');
    await page.waitForLoadState('networkidle');

    // Page should load without critical errors
    // It might show login or setup wizard depending on initialized state
    const hasPassword = await page.locator('input[type="password"], textbox[name*="Password" i]').first().isVisible({ timeout: 10000 }).catch(() => false);
    const hasSetupWizard = await page.locator('text=Welcome to Yaimbo, text=Setup, text=Create Account').first().isVisible().catch(() => false);

    // Either login form or setup wizard is valid
    expect(hasPassword || hasSetupWizard).toBeTruthy();
  });

  test('Unauthenticated request redirects appropriately', async ({ page }) => {
    // Try to access protected route
    await page.goto('/tenants');
    await page.waitForLoadState('networkidle');

    // Should redirect to login or setup wizard
    const isOnLogin = page.url().includes('/login');
    const isOnRootOrSetup = page.url().endsWith('/') || page.url().includes('setup');
    const hasLoginOrSetup = await page.locator('input[type="password"], text=Welcome to Yaimbo').first().isVisible().catch(() => false);

    expect(isOnLogin || isOnRootOrSetup || hasLoginOrSetup).toBeTruthy();
  });

  test('Static assets load correctly', async ({ page }) => {
    await page.goto('/login');

    // Check that no critical errors occurred
    const errors: string[] = [];
    page.on('pageerror', (error) => {
      errors.push(error.message);
    });

    // Wait for page to fully load
    await page.waitForLoadState('networkidle');

    // Filter out non-critical errors
    const criticalErrors = errors.filter(
      (e) => !e.includes('ResizeObserver') && !e.includes('WebSocket')
    );

    expect(criticalErrors).toHaveLength(0);
  });

  test('API authentication works', async ({ request }) => {
    // Try accessing protected endpoint without auth (use absolute API URL)
    const response = await request.get(`${API_BASE}/api/tenants`);

    // Should return 401 Unauthorized
    expect(response.status()).toBe(401);
  });

  test('Health check endpoints respond', async ({ request }) => {
    // Check various health endpoints that should always work (use absolute API URL)
    const endpoints = [
      `${API_BASE}/api/status`,
    ];

    for (const endpoint of endpoints) {
      const response = await request.get(endpoint);
      expect(response.ok()).toBeTruthy();
    }
  });

  test('Setup wizard detection works', async ({ request }) => {
    // Check setup status (use absolute API URL)
    const response = await request.get(`${API_BASE}/api/setup/status`);
    expect(response.ok()).toBeTruthy();

    const status = await response.json();

    // Should have expected fields
    expect(status).toHaveProperty('initialized');
    expect(status).toHaveProperty('needs_setup');
  });

  test('Flutter app renders without crash', async ({ page }) => {
    // Listen for console errors
    const consoleErrors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') {
        consoleErrors.push(msg.text());
      }
    });

    await page.goto('/login');
    await page.waitForLoadState('networkidle');

    // Give Flutter time to render
    await page.waitForTimeout(2000);

    // Check for Flutter-specific crash indicators
    const hasFlutterError = await page.locator('text=Error').isVisible().catch(() => false);
    const hasFlutterWidget = await page.locator('flt-glass-pane, canvas').isVisible().catch(() => false);

    // Either no error OR Flutter rendered something
    expect(hasFlutterError && !hasFlutterWidget).toBeFalsy();
  });
});
