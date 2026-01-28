/**
 * Home Page Tests for yaimbo-web
 *
 * Tests the public landing page.
 */

import { test, expect } from '@playwright/test';
import { waitForFlutterLoad, setupYaimboBypass } from '../../../../helpers/flutter.helper';

const YAIMBO_WEB_URL = process.env.YAIMBO_WEB_URL || 'http://localhost:8090';

test.describe('yaimbo-web Home Page', () => {
  test.beforeEach(async ({ page }) => {
    // Bypass the "Coming Soon" screen for E2E testing
    await setupYaimboBypass(page, YAIMBO_WEB_URL);
    await page.goto(`${YAIMBO_WEB_URL}?e2e=1`);
    await waitForFlutterLoad(page);
  });

  test('displays hero section', async ({ page }) => {
    // Look for main heading content - use text selectors
    const heroContent = page.getByText(/Yaimbo|firewall|WAF|proxy/i);
    await expect(heroContent.first()).toBeVisible({ timeout: 10000 });
  });

  test('has navigation links', async ({ page }) => {
    // Check for navigation menu items using role-based selectors
    // The nav bar has: Features, Pricing, Agencies, Install, Documentation, Sign In, Get Started
    const navItems = ['Pricing', 'Features', 'Documentation'];

    for (const item of navItems) {
      const link = page.getByRole('button', { name: item });
      await expect(link.first()).toBeVisible({ timeout: 5000 });
    }
  });

  test('has call-to-action button', async ({ page }) => {
    // Look for Get Started or similar CTA
    const ctaButton = page.getByRole('button', { name: /get started|start|try|sign up|login|log in/i });
    await expect(ctaButton.first()).toBeVisible({ timeout: 10000 });
  });

  test('navigates to login', async ({ page }) => {
    // Click on Log In link/button
    const loginLink = page.getByRole('button', { name: /log in|login|sign in/i });
    await loginLink.first().click({ force: true });
    await page.waitForTimeout(2000);

    // Should navigate to login page
    expect(page.url()).toContain('/login');
  });

  test('navigates to pricing', async ({ page }) => {
    // Click on Pricing link
    const pricingLink = page.getByText('Pricing', { exact: false }).first();
    await pricingLink.click({ force: true });
    await page.waitForTimeout(2000);

    // Should navigate to pricing page
    expect(page.url()).toContain('/pricing');
  });
});
