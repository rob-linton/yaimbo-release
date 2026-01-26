import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Login Screen.
 * Supports all three login modes: tenant, super-admin, and team member.
 */
export class LoginPage {
  readonly page: Page;

  // Tab selectors
  readonly tenantTab: Locator;
  readonly superAdminTab: Locator;

  // Common inputs
  readonly passwordInput: Locator;
  readonly submitButton: Locator;
  readonly errorMessage: Locator;

  // Tenant login inputs
  readonly tenantIdInput: Locator;

  // Super admin inputs
  readonly emailInput: Locator;

  // Team member inputs
  readonly teamMemberCheckbox: Locator;
  readonly usernameInput: Locator;

  constructor(page: Page) {
    this.page = page;

    // Tabs - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.tenantTab = page.locator('[flt-semantics-identifier="login-tenant-tab"]').or(
      page.locator('text=Tenant').first()
    );
    this.superAdminTab = page.locator('[flt-semantics-identifier="login-super-admin-tab"]').or(
      page.locator('text=Super Admin').or(page.locator('text=Administrator'))
    );

    // Inputs - use Flutter semantics identifiers with fallbacks
    this.tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]').or(
      page.locator('input').filter({ hasText: '' }).first()
    );
    this.emailInput = page.locator('[flt-semantics-identifier="login-email-input"]').or(
      page.locator('input[type="email"]')
    );
    this.usernameInput = page.locator('[flt-semantics-identifier="login-username-input"]');
    this.passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]').or(
      page.locator('input[type="password"]')
    );

    // Team member checkbox
    this.teamMemberCheckbox = page.locator('[flt-semantics-identifier="login-team-member-checkbox"]').or(
      page.locator('input[type="checkbox"]')
    );

    // Submit button
    this.submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]').or(
      page.locator('button:has-text("Sign In")').or(page.locator('button:has-text("Login")'))
    );

    // Error message
    this.errorMessage = page.locator('[flt-semantics-identifier="login-error-message"]').or(
      page.locator('.error, [role="alert"]').filter({ hasText: /error|invalid|failed/i })
    );
  }

  /**
   * Navigate to the login page
   */
  async goto(): Promise<void> {
    await this.page.goto('/login');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Login as a tenant admin
   */
  async loginAsTenant(tenantId: string, password: string): Promise<void> {
    // Ensure tenant tab is selected (it's default, but be explicit)
    const isTenantTabVisible = await this.tenantTab.isVisible().catch(() => false);
    if (isTenantTabVisible) {
      await this.tenantTab.click();
    }

    // Fill form
    await this.tenantIdInput.fill(tenantId);
    await this.passwordInput.fill(password);

    // Submit
    await this.submitButton.click();
  }

  /**
   * Login as a super admin (yaimbo-web account)
   */
  async loginAsSuperAdmin(email: string, password: string): Promise<void> {
    // Switch to super admin tab
    await this.superAdminTab.click();

    // Wait for email field to appear
    await this.emailInput.waitFor({ state: 'visible', timeout: 5000 });

    // Fill form
    await this.emailInput.fill(email);
    await this.passwordInput.fill(password);

    // Submit
    await this.submitButton.click();
  }

  /**
   * Login as a team member (operator)
   */
  async loginAsTeamMember(tenantId: string, username: string, password: string): Promise<void> {
    // Enable team member mode
    await this.teamMemberCheckbox.check();

    // Wait for username field to appear
    await this.usernameInput.waitFor({ state: 'visible', timeout: 5000 });

    // Fill form
    await this.tenantIdInput.fill(tenantId);
    await this.usernameInput.fill(username);
    await this.passwordInput.fill(password);

    // Submit
    await this.submitButton.click();
  }

  /**
   * Wait for successful login (redirect to dashboard)
   */
  async waitForLoginSuccess(): Promise<void> {
    await this.page.waitForURL('/', { timeout: 15000 });
  }

  /**
   * Wait for login error to appear
   */
  async waitForError(): Promise<void> {
    await this.errorMessage.waitFor({ state: 'visible', timeout: 5000 });
  }

  /**
   * Get the error message text
   */
  async getErrorMessage(): Promise<string> {
    return this.errorMessage.textContent() || '';
  }

  /**
   * Check if we're on the login page
   */
  async isOnLoginPage(): Promise<boolean> {
    const url = this.page.url();
    return url.includes('/login');
  }

  /**
   * Assert successful login
   */
  async assertLoggedIn(): Promise<void> {
    await expect(this.page).toHaveURL('/');
  }

  /**
   * Assert login failed with error
   */
  async assertLoginFailed(): Promise<void> {
    await expect(this.errorMessage).toBeVisible();
  }
}
