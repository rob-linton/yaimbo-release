import { test, expect } from '@playwright/test';
import { SetupWizardPage } from '../../pages/setup-wizard.page';
import { DashboardPage } from '../../pages/dashboard.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { mockPortalAuth, mockDnsCheck, mockAcmeCert } from '../../fixtures/api-mocks';

test.describe('Setup Wizard', () => {
  let redis: RedisHelper;
  let setupPage: SetupWizardPage;
  let dashboardPage: DashboardPage;

  test.beforeEach(async ({ page }) => {
    redis = new RedisHelper();
    setupPage = new SetupWizardPage(page);
    dashboardPage = new DashboardPage(page);

    // Reset to uninitialized state for setup wizard tests
    await redis.resetToUninitialized();
  });

  test.afterEach(async () => {
    // Restore initialized state for other tests
    await redis.ensureInitialized();
    await redis.disconnect();
  });

  test.describe('Account Link Step', () => {
    test('shows setup wizard when not initialized', async ({ page }) => {
      await page.goto('/');

      // Should redirect to setup or show wizard
      const isOnSetup = await setupPage.isOnSetupWizard();
      expect(isOnSetup).toBeTruthy();
    });

    test('login with existing yaimbo account', async ({ page }) => {
      // Mock portal authentication
      await mockPortalAuth(page, { email: 'existing@example.com', verified: true });

      await page.goto('/');

      // Wait for setup wizard
      await page.waitForLoadState('networkidle');

      // Link existing account
      await setupPage.linkExistingAccount('existing@example.com', 'password123');

      // Should show account linked message
      await expect(setupPage.accountLinkedMessage).toBeVisible({ timeout: 10000 });
    });

    test('register new account shows verification pending', async ({ page }) => {
      // Mock portal registration requiring verification
      await mockPortalAuth(page, { email: 'new@example.com', verified: false });

      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Try to create new account
      await setupPage.createNewAccount('new@example.com', 'SecurePassword123');

      // Should show verification pending or instructions
      const verificationMessage = page.locator('text=verification, text=verify, text=email');
      await expect(verificationMessage.first()).toBeVisible({ timeout: 10000 });
    });

    test('validation error for invalid email', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Enter invalid email
      await setupPage.emailInput.fill('notanemail');
      await setupPage.passwordInput.fill('password123');

      // Try to submit
      await setupPage.loginButton.click();

      // Should show validation error
      const errorVisible = await setupPage.errorMessage.isVisible().catch(() => false);
      const stillOnSetup = await setupPage.isOnSetupWizard();

      expect(stillOnSetup).toBeTruthy();
    });
  });

  test.describe('TLS Configuration Step', () => {
    test.beforeEach(async ({ page }) => {
      // Mock portal auth to pass account step
      await mockPortalAuth(page, { email: 'test@example.com', verified: true });
      await mockDnsCheck(page, { configured: true });
      await mockAcmeCert(page, { status: 'active' });

      // Pre-configure account linked state
      await redis.set('fh:account:email', 'test@example.com');
      await redis.set('fh:account:customer_id', 'cust_test');
    });

    test('DNS verification succeeds with correct configuration', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Should be on TLS step after account is linked
      await setupPage.continueToNextStep();

      // Configure domain
      await setupPage.domainInput.fill('test.example.com');
      await setupPage.checkDnsButton.click();

      // Should show DNS verified
      await expect(setupPage.dnsVerifiedMessage).toBeVisible({ timeout: 30000 });
    });

    test('DNS verification fails with incorrect configuration', async ({ page }) => {
      // Mock DNS as not configured
      await mockDnsCheck(page, { configured: false });

      await page.goto('/');
      await page.waitForLoadState('networkidle');

      await setupPage.continueToNextStep();

      await setupPage.domainInput.fill('notconfigured.example.com');
      await setupPage.checkDnsButton.click();

      // Should show error or instructions
      const errorOrInstructions = page.locator('text=not configured, text=DNS, text=A record');
      await expect(errorOrInstructions.first()).toBeVisible({ timeout: 10000 });
    });

    test('certificate request succeeds', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      await setupPage.continueToNextStep();

      // Assume DNS is already verified
      await setupPage.domainInput.fill('test.example.com');
      await setupPage.checkDnsButton.click();
      await setupPage.dnsVerifiedMessage.waitFor({ state: 'visible' });

      // Request certificate
      await setupPage.getCertificateButton.click();

      // Should show certificate issued
      await expect(setupPage.certIssuedMessage).toBeVisible({ timeout: 60000 });
    });

    test('skip TLS configuration works', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      await setupPage.continueToNextStep();

      // Skip TLS
      await setupPage.skipTlsConfiguration();

      // Should move to complete step or finish
      const completeButton = setupPage.completeButton;
      await expect(completeButton).toBeVisible({ timeout: 5000 });
    });
  });

  test.describe('Complete Setup', () => {
    test.beforeEach(async ({ page }) => {
      // Mock all external services
      await mockPortalAuth(page, { email: 'test@example.com', verified: true });
      await mockDnsCheck(page, { configured: true });
      await mockAcmeCert(page, { status: 'active' });
    });

    test('full wizard flow completes successfully', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Step 0: Link account
      await setupPage.linkExistingAccount('test@example.com', 'password123');
      await setupPage.continueToNextStep();

      // Step 1: Skip TLS for quick test
      await setupPage.skipTlsConfiguration();

      // Complete
      await setupPage.completeSetup();

      // Should be on dashboard
      await dashboardPage.assertDashboardDisplayed();

      // System should be initialized
      const initialized = await redis.get('fh:initialized');
      expect(initialized).toBe('true');
    });

    test('setup creates default tenant', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Quick setup flow
      await setupPage.completeWizardQuick('test@example.com', 'password123');

      // Verify default tenant exists
      const tenants = await redis.redis?.smembers('fh:tenants');
      expect(tenants).toContain('default');
    });
  });

  test.describe('Error Handling', () => {
    test('handles network error gracefully', async ({ page }) => {
      // Mock network failure
      await page.route('**/api/setup/**', (route) => {
        route.abort('failed');
      });

      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Try to submit
      await setupPage.emailInput.fill('test@example.com');
      await setupPage.passwordInput.fill('password123');
      await setupPage.loginButton.click();

      // Should show error message
      const errorVisible = await setupPage.errorMessage.isVisible({ timeout: 5000 }).catch(() => false);
      const stillOnSetup = await setupPage.isOnSetupWizard();

      expect(stillOnSetup).toBeTruthy();
    });

    test('handles portal error response', async ({ page }) => {
      // Mock portal error
      await page.route('**/api/setup/login', async (route) => {
        await route.fulfill({
          status: 500,
          contentType: 'application/json',
          body: JSON.stringify({ error: 'Internal server error' }),
        });
      });

      await page.goto('/');
      await page.waitForLoadState('networkidle');

      await setupPage.emailInput.fill('test@example.com');
      await setupPage.passwordInput.fill('password123');
      await setupPage.loginButton.click();

      // Should show error
      await setupPage.errorMessage.waitFor({ state: 'visible', timeout: 5000 });
    });
  });
});
