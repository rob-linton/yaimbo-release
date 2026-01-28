import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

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

    // Use flt-semantics-identifier which Flutter Web exports to DOM
    // Tabs
    this.tenantTab = page.locator('[flt-semantics-identifier="login-tenant-tab"]');
    this.superAdminTab = page.locator('[flt-semantics-identifier="login-super-admin-tab"]');

    // Inputs
    this.tenantIdInput = page.locator('[flt-semantics-identifier="login-tenant-id-input"]');
    this.emailInput = page.locator('[flt-semantics-identifier="login-email-input"]');
    this.usernameInput = page.locator('[flt-semantics-identifier="login-username-input"]');
    this.passwordInput = page.locator('[flt-semantics-identifier="login-password-input"]');

    // Team member checkbox
    this.teamMemberCheckbox = page.locator('[flt-semantics-identifier="login-team-member-checkbox"]');

    // Submit button
    this.submitButton = page.locator('[flt-semantics-identifier="login-submit-button"]');

    // Error message
    this.errorMessage = page.locator('[flt-semantics-identifier="login-error-message"]');
  }

  /**
   * Navigate to the login page
   */
  async goto(): Promise<void> {
    await this.page.goto('/login');
    await this.page.waitForLoadState('networkidle');
    // Wait for Flutter to render the semantics tree
    await this.page.waitForTimeout(1000);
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

    // Wait for form to be ready - Flutter Web may take time to render semantics
    await this.tenantIdInput.waitFor({ state: 'visible', timeout: 15000 });

    // Fill form using Flutter-compatible method
    await flutterFill(this.page, this.tenantIdInput, tenantId);
    await flutterFill(this.page, this.passwordInput, password);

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

    // Fill form using Flutter-compatible method
    await flutterFill(this.page, this.emailInput, email);
    await flutterFill(this.page, this.passwordInput, password);

    // Submit
    await this.submitButton.click();
  }

  /**
   * Login as a team member (operator)
   */
  async loginAsTeamMember(tenantId: string, username: string, password: string): Promise<void> {
    // Wait for Flutter to render the semantics tree
    await this.page.waitForTimeout(1000);

    // Ensure tenant tab is selected (team member checkbox only shows in tenant mode)
    await this.tenantTab.waitFor({ state: 'visible', timeout: 15000 });
    await this.tenantTab.click();

    // Wait for the team member checkbox to be visible
    await this.teamMemberCheckbox.waitFor({ state: 'visible', timeout: 15000 });

    // Enable team member mode
    await this.teamMemberCheckbox.click();
    await this.page.waitForTimeout(300);

    // Wait for username field to appear
    await this.usernameInput.waitFor({ state: 'visible', timeout: 10000 });

    // Fill form using Flutter-compatible method
    await flutterFill(this.page, this.tenantIdInput, tenantId);
    await flutterFill(this.page, this.usernameInput, username);
    await flutterFill(this.page, this.passwordInput, password);

    // Submit
    await this.submitButton.click();
  }

  /**
   * Wait for successful login (redirect to dashboard)
   */
  async waitForLoginSuccess(): Promise<void> {
    // Accept both "/" and "/_admin/" as valid post-login URLs
    await this.page.waitForURL(/\/((_admin\/)?)?$/, { timeout: 15000 });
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
    const text = await this.errorMessage.textContent();
    return text || '';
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
