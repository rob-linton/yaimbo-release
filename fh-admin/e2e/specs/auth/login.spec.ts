import { test, expect } from '@playwright/test';
import { LoginPage } from '../../pages/login.page';
import { DashboardPage } from '../../pages/dashboard.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { defaultTestTenant, teamMemberCredentials, superAdminCredentials } from '../../fixtures/test-data';
import { mockPortalAuth } from '../../fixtures/api-mocks';

test.describe('Authentication - Login', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let dashboardPage: DashboardPage;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupTestTenant(defaultTestTenant.id, defaultTestTenant.password, {
      email: defaultTestTenant.email,
      companyName: defaultTestTenant.companyName,
    });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    dashboardPage = new DashboardPage(page);
  });

  test.describe('Tenant Login', () => {
    test('successful login with valid credentials', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);
      await loginPage.waitForLoginSuccess();

      await dashboardPage.assertDashboardDisplayed();
    });

    test('failed login with invalid password', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, 'wrongpassword');

      await loginPage.waitForError();
      await loginPage.assertLoginFailed();

      // Should still be on login page
      expect(await loginPage.isOnLoginPage()).toBeTruthy();
    });

    test('failed login with non-existent tenant', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant('nonexistent-tenant', 'anypassword');

      await loginPage.waitForError();
      await loginPage.assertLoginFailed();
    });

    test('empty credentials show validation error', async ({ page }) => {
      await loginPage.goto();

      // Try to submit with empty fields
      await loginPage.submitButton.click();

      // Should show some form of validation error or remain on login
      expect(await loginPage.isOnLoginPage()).toBeTruthy();
    });
  });

  test.describe('Super Admin Login', () => {
    test('successful login with yaimbo account', async ({ page }) => {
      // Mock the portal authentication
      await mockPortalAuth(page, { email: superAdminCredentials.email });

      await loginPage.goto();
      await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);

      // Should redirect to dashboard
      await loginPage.waitForLoginSuccess();
      await dashboardPage.assertDashboardDisplayed();
    });

    test('failed login with invalid credentials', async ({ page }) => {
      // Mock portal to return error
      await page.route('**/api/auth/login', async (route) => {
        const request = route.request();
        const postData = request.postDataJSON();

        if (postData?.email) {
          await route.fulfill({
            status: 401,
            contentType: 'application/json',
            body: JSON.stringify({ error: 'Invalid credentials' }),
          });
        } else {
          await route.continue();
        }
      });

      await loginPage.goto();
      await loginPage.loginAsSuperAdmin('wrong@example.com', 'wrongpassword');

      await loginPage.waitForError();
      expect(await loginPage.isOnLoginPage()).toBeTruthy();
    });
  });

  test.describe('Team Member Login', () => {
    test.beforeAll(async () => {
      // Setup team member user
      await redis.setupTestUser(
        defaultTestTenant.id,
        teamMemberCredentials.username,
        teamMemberCredentials.password,
        teamMemberCredentials.role
      );
    });

    test('successful login as team member', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTeamMember(
        defaultTestTenant.id,
        teamMemberCredentials.username,
        teamMemberCredentials.password
      );

      await loginPage.waitForLoginSuccess();
      await dashboardPage.assertDashboardDisplayed();
    });

    test('failed login with wrong username', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTeamMember(
        defaultTestTenant.id,
        'wronguser',
        teamMemberCredentials.password
      );

      await loginPage.waitForError();
      expect(await loginPage.isOnLoginPage()).toBeTruthy();
    });

    test('failed login with wrong password', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTeamMember(
        defaultTestTenant.id,
        teamMemberCredentials.username,
        'wrongpassword'
      );

      await loginPage.waitForError();
      expect(await loginPage.isOnLoginPage()).toBeTruthy();
    });
  });

  test.describe('Session Persistence', () => {
    test('session persists after page reload', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);
      await loginPage.waitForLoginSuccess();

      // Reload the page
      await page.reload();
      await page.waitForLoadState('networkidle');

      // Should still be logged in (dashboard visible)
      await dashboardPage.assertDashboardDisplayed();
    });

    test('session persists with browser navigation', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);
      await loginPage.waitForLoginSuccess();

      // Navigate to another page
      await dashboardPage.navigateToSettings();

      // Go back
      await page.goBack();

      // Should still be logged in
      const isOnLogin = await loginPage.isOnLoginPage();
      expect(isOnLogin).toBeFalsy();
    });
  });

  test.describe('Logout', () => {
    test('logout clears session', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);
      await loginPage.waitForLoginSuccess();

      // Find and click logout (usually in sidebar or header)
      const logoutButton = page.locator('button:has-text("Logout"), a:has-text("Logout"), [data-testid="logout-button"]');
      await logoutButton.click();

      // Should be redirected to login
      await page.waitForURL('/login');

      // Trying to access protected route should redirect to login
      await page.goto('/tenants');
      await expect(page).toHaveURL('/login');
    });
  });
});
