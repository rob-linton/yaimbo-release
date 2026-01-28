/**
 * Login Tests for yaimbo-web
 *
 * Tests the customer authentication flow.
 */

import { test, expect } from '@playwright/test';
import { flutterFill, flutterClick, waitForFlutterLoad, setupYaimboBypass } from '../../../../helpers/flutter.helper';

const YAIMBO_WEB_URL = process.env.YAIMBO_WEB_URL || 'http://localhost:8090';
const TEST_EMAIL = process.env.TEST_CUSTOMER_EMAIL || 'admin@example.com';
const TEST_PASSWORD = process.env.TEST_CUSTOMER_PASSWORD || 'example-password';

test.describe('yaimbo-web Login', () => {
  test.beforeEach(async ({ page }) => {
    // Bypass the "Coming Soon" screen for E2E testing
    await setupYaimboBypass(page, YAIMBO_WEB_URL);
    await page.goto(`${YAIMBO_WEB_URL}/login?e2e=1`);
    await waitForFlutterLoad(page);
  });

  test('displays login form', async ({ page }) => {
    // Use role-based selectors that work with Flutter Web semantics
    const emailField = page.getByRole('textbox', { name: /email/i });
    const passwordField = page.getByRole('textbox', { name: /password/i });
    const loginButton = page.getByRole('button', { name: /sign in/i });

    await expect(emailField).toBeVisible({ timeout: 10000 });
    await expect(passwordField).toBeVisible({ timeout: 10000 });
    await expect(loginButton).toBeVisible({ timeout: 10000 });
  });

  test('shows error for invalid credentials', async ({ page }) => {
    const emailField = page.getByRole('textbox', { name: /email/i });
    const passwordField = page.getByRole('textbox', { name: /password/i });
    const loginButton = page.getByRole('button', { name: /sign in/i });

    await flutterFill(page, emailField, 'invalid@test.local');
    await flutterFill(page, passwordField, 'WrongPassword123');
    await flutterClick(loginButton);

    await page.waitForTimeout(2000);

    // Should show an error message or stay on login page
    const errorMessage = page.getByText(/invalid|error|incorrect|failed/i);
    const isStillOnLogin = page.url().includes('/login');

    expect(isStillOnLogin || (await errorMessage.first().isVisible().catch(() => false))).toBeTruthy();
  });

  test('successful login redirects to portal', async ({ page }) => {
    const emailField = page.getByRole('textbox', { name: /email/i });
    const passwordField = page.getByRole('textbox', { name: /password/i });
    const loginButton = page.getByRole('button', { name: /sign in/i });

    await flutterFill(page, emailField, TEST_EMAIL);
    await flutterFill(page, passwordField, TEST_PASSWORD);
    await flutterClick(loginButton);

    // Wait for navigation
    await page.waitForTimeout(3000);

    // Should redirect to portal/dashboard
    const currentUrl = page.url();
    expect(currentUrl.includes('/portal') || currentUrl.includes('/dashboard')).toBeTruthy();
  });

  test('has link to register', async ({ page }) => {
    // The sign up button/link
    const registerLink = page.getByRole('button', { name: /sign up/i });
    await expect(registerLink).toBeVisible({ timeout: 10000 });
  });

  test('register link navigates to registration page', async ({ page }) => {
    const registerLink = page.getByRole('button', { name: /sign up/i });
    await registerLink.click({ force: true });
    await page.waitForTimeout(2000);

    expect(page.url()).toContain('/register');
  });
});
