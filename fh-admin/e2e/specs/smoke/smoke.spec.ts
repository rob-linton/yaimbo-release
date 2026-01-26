import { test, expect } from '@playwright/test';

/**
 * Smoke tests - Critical path tests that must pass for deployment.
 * These tests verify basic system functionality without complex setup.
 */

test.describe('Smoke Tests @smoke', () => {
  test('API status endpoint returns OK', async ({ request }) => {
    const response = await request.get('/api/status');

    expect(response.status()).toBe(200);

    const body = await response.json();
    expect(body.status).toBe('ok');
    expect(body.redis).toBe(true);
  });

  test('Login page loads successfully', async ({ page }) => {
    await page.goto('/login');

    // Page should load without errors
    await expect(page).toHaveURL('/login');

    // Should see login form elements
    const hasLoginForm = await page.locator('input[type="password"]').isVisible();
    expect(hasLoginForm).toBeTruthy();
  });

  test('Unauthenticated request redirects to login', async ({ page }) => {
    // Try to access protected route
    await page.goto('/tenants');

    // Should redirect to login
    await expect(page).toHaveURL('/login');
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
    // Try accessing protected endpoint without auth
    const response = await request.get('/api/tenants');

    // Should return 401 Unauthorized
    expect(response.status()).toBe(401);
  });

  test('Health check endpoints respond', async ({ request }) => {
    // Check various health endpoints that should always work
    const endpoints = [
      '/api/status',
    ];

    for (const endpoint of endpoints) {
      const response = await request.get(endpoint);
      expect(response.ok()).toBeTruthy();
    }
  });

  test('Setup wizard detection works', async ({ page, request }) => {
    // Check setup status
    const response = await request.get('/api/setup/status');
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
