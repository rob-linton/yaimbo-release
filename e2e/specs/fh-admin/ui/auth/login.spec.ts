import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { DashboardPage } from '../../../../pages/fh-admin/dashboard.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { defaultTestTenant, teamMemberCredentials, superAdminCredentials } from '../../../../fixtures/test-data';
import { mockSuperAdminAuth } from '../../../../fixtures/api-mocks';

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
      // Mock the auth endpoint for super admin login
      await mockSuperAdminAuth(page, { email: superAdminCredentials.email });

      await loginPage.goto();
      await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);

      // Should redirect to dashboard
      await loginPage.waitForLoginSuccess();
      await dashboardPage.assertDashboardDisplayed();
    });

    test('failed login with invalid credentials', async ({ page }) => {
      // Mock auth endpoint to return error
      await mockSuperAdminAuth(page, {
        email: 'wrong@example.com',
        shouldFail: true,
        errorMessage: 'Invalid credentials'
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

      // Navigate directly via URL (sidebars are tricky in Flutter web semantics)
      await page.goto('/routes');
      await page.waitForLoadState('networkidle');
      await expect(page).toHaveURL('/routes');

      // Go back
      await page.goBack();
      await page.waitForLoadState('networkidle');

      // Should still be logged in (not redirected to login)
      const isOnLogin = await loginPage.isOnLoginPage();
      expect(isOnLogin).toBeFalsy();
    });
  });

  test.describe('Logout', () => {
    test('logout clears session', async ({ page }) => {
      await loginPage.goto();
      await loginPage.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);
      await loginPage.waitForLoginSuccess();

      // Use the API to logout since sidebar semantics are hard to target in Flutter web
      await page.evaluate(async () => {
        const token = localStorage.getItem('fh_admin_token');
        if (token) {
          await fetch('/api/auth/logout', {
            method: 'POST',
            headers: { 'Authorization': `Bearer ${token}` }
          });
          localStorage.removeItem('fh_admin_token');
        }
      });

      // Navigate to force auth check
      await page.goto('/');
      await page.waitForLoadState('networkidle');

      // Should be redirected to login
      await expect(page).toHaveURL('/login');
    });
  });
});
