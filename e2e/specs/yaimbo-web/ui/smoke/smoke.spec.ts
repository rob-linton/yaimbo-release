/**
 * Smoke Tests for yaimbo-web
 *
 * Quick verification that the application is running and basic pages load.
 * These tests run first to fail fast if something fundamental is broken.
 */

import { test, expect } from '@playwright/test';
import { waitForFlutterLoad, setupYaimboBypass } from '../../../../helpers/flutter.helper';

const YAIMBO_WEB_URL = process.env.YAIMBO_WEB_URL || 'http://localhost:8090';

test.describe('yaimbo-web Smoke Tests', () => {
  test.beforeEach(async ({ page }) => {
    // Bypass the "Coming Soon" screen for E2E testing
    await setupYaimboBypass(page, YAIMBO_WEB_URL);
  });

  test('home page loads', async ({ page }) => {
    await page.goto(`${YAIMBO_WEB_URL}?e2e=1`);
    await waitForFlutterLoad(page);

    // Look for any Yaimbo branding or main content
    // Flutter apps may have generic title, check for content instead
    expect(page.url()).toContain(YAIMBO_WEB_URL.replace('http://', '').replace('https://', ''));
  });

  test('login page loads', async ({ page }) => {
    await page.goto(`${YAIMBO_WEB_URL}/login?e2e=1`);
    await waitForFlutterLoad(page);

    // Login form should have email and password fields - use role-based selectors
    const emailField = page.getByRole('textbox', { name: /email/i });
    await expect(emailField).toBeVisible({ timeout: 10000 });
  });

  test('pricing page loads', async ({ page }) => {
    await page.goto(`${YAIMBO_WEB_URL}/pricing?e2e=1`);
    await waitForFlutterLoad(page);

    // Pricing page should have tier names - use text content
    // Use getByText or check for any pricing-related content
    const pricingContent = page.getByText(/Personal|Professional|Business|Free/i);
    await expect(pricingContent.first()).toBeVisible({ timeout: 10000 });
  });

  test('API health check', async ({ request }) => {
    const response = await request.get(`${YAIMBO_WEB_URL}/health`);
    expect(response.ok()).toBeTruthy();
    const text = await response.text();
    expect(text).toBe('ok');
  });

  test('API status endpoint', async ({ request }) => {
    const response = await request.get(`${YAIMBO_WEB_URL}/api/status`);
    expect(response.ok()).toBeTruthy();

    const json = await response.json();
    expect(json.status).toBe('ok');
    expect(json.version).toBeDefined();
  });
});
