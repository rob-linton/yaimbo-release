import { test, expect } from '@playwright/test';
import { SetupWizardPage } from '../../../../pages/fh-admin/setup-wizard.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { mockPortalAuth } from '../../../../fixtures/api-mocks';

// Setup wizard tests MUST run serially and isolated because they modify
// the fh:initialized flag which affects all other tests
test.describe.configure({ mode: 'serial' });

test.describe('Setup Wizard', () => {
  let redis: RedisHelper;
  let setupPage: SetupWizardPage;
  let wasInitialized: boolean;

  test.beforeAll(async () => {
    // Connect to Redis once for the whole test suite
    redis = new RedisHelper();

    // Save initial state
    const initState = await redis.get('fh:initialized');
    wasInitialized = initState === 'true';
  });

  test.beforeEach(async ({ page }) => {
    setupPage = new SetupWizardPage(page);

    // Reset to uninitialized state for setup wizard tests
    await redis.resetToUninitialized();
  });

  test.afterEach(async () => {
    // ALWAYS restore initialized state for other tests immediately
    await redis.ensureInitialized();
  });

  test.afterAll(async () => {
    // Ensure initialized state is restored and disconnect
    await redis.ensureInitialized();
    await redis.disconnect();
  });

  test.describe('Account Link Step', () => {
    test('shows setup wizard when not initialized', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Should redirect to setup or show wizard
      const isOnSetup = await setupPage.isOnSetupWizard();
      expect(isOnSetup).toBeTruthy();
    });

    test('displays create account form', async ({ page }) => {
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      await expect(setupPage.emailInput).toBeVisible({ timeout: 15000 });
      await expect(setupPage.passwordInput).toBeVisible();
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

      // The app should fall back to the login form
      await expect(
        page.locator('[flt-semantics-identifier="login-submit-button"]')
      ).toBeVisible({ timeout: 15000 });
    });
  });
});
