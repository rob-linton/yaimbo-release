import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Users (Team Members) management screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class UsersPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(tenantId?: string): Promise<void> {
    if (tenantId) {
      await this.page.goto(`/tenants/${tenantId}/users`);
    } else {
      await this.page.goto('/users');
    }
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Users').or(this.page.locator('text=Team Members')).first();
  }

  // Create user button
  get createButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="create-user-button"]').or(
      this.page.locator('button').filter({ hasText: /create|add|new/i })
    );
  }

  // User list/table
  get userTable(): Locator {
    return this.page.locator('[flt-semantics-identifier="users-table"]').or(
      this.page.locator('table').first()
    );
  }

  // Search input
  get searchInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="users-search"]').or(
      this.page.locator('text=Search').locator('..').locator('input')
    );
  }

  // Create/Edit form fields
  get usernameInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-username-input"]').or(
      this.page.locator('text=Username').locator('..').locator('input')
    );
  }

  get passwordInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-password-input"]').or(
      this.page.locator('text=Password').locator('..').locator('input')
    );
  }

  get confirmPasswordInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-confirm-password-input"]').or(
      this.page.locator('text=Confirm').locator('..').locator('input')
    );
  }

  // Role selector
  get roleAdminOption(): Locator {
    return this.page.locator('text=Admin').or(this.page.locator('text=admin'));
  }

  get roleOperatorOption(): Locator {
    return this.page.locator('text=Operator').or(this.page.locator('text=operator'));
  }

  get roleSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-role-select"]').or(
      this.page.locator('text=Role').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Enabled toggle
  get enabledToggle(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-enabled-toggle"]').or(
      this.page.locator('text=Enabled').locator('..').locator('[role="switch"], input[type="checkbox"]')
    );
  }

  // Form buttons
  get submitButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-submit-button"]').or(
      this.page.locator('button').filter({ hasText: /save|create|submit/i })
    );
  }

  get cancelButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="user-cancel-button"]').or(
      this.page.locator('button').filter({ hasText: /cancel/i })
    );
  }

  // Dialogs
  get confirmDialog(): Locator {
    return this.page.locator('[flt-semantics-identifier="confirm-dialog"]').or(
      this.page.locator('[role="dialog"]')
    );
  }

  get confirmButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="confirm-button"]').or(
      this.confirmDialog.locator('button').filter({ hasText: /confirm|yes|delete/i })
    );
  }

  // Notifications
  get successMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="success-message"]').or(
      this.page.locator('text=success').or(this.page.locator('text=created').or(this.page.locator('text=updated')))
    );
  }

  get errorMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="error-message"]').or(
      this.page.locator('text=error').or(this.page.locator('text=failed'))
    );
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('[flt-semantics-identifier="loading"]').or(
      this.page.locator('role=progressbar')
    );
  }

  // Empty state
  get emptyState(): Locator {
    return this.page.locator('[flt-semantics-identifier="empty-state"]').or(
      this.page.locator('text=No users').or(this.page.locator('text=No team members'))
    );
  }

  // Actions

  /**
   * Get user row by username
   */
  getUserRow(username: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="user-row-${username}"]`).or(
      this.page.locator(`text=${username}`).locator('..').locator('..')
    );
  }

  /**
   * Click create button
   */
  async clickCreate(): Promise<void> {
    await this.createButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Create a new user
   */
  async createUser(data: {
    username: string;
    password: string;
    role: 'admin' | 'operator';
  }): Promise<void> {
    await this.clickCreate();

    await this.usernameInput.waitFor({ state: 'visible' });
    await flutterFill(this.page, this.usernameInput, data.username);
    await flutterFill(this.page, this.passwordInput, data.password);

    // Select role
    if (data.role === 'admin') {
      await this.roleAdminOption.click();
    } else {
      await this.roleOperatorOption.click();
    }

    await this.submitButton.click();
  }

  /**
   * Search for a user
   */
  async search(query: string): Promise<void> {
    await flutterFill(this.page, this.searchInput, query);
    await this.page.waitForTimeout(500);
  }

  /**
   * Click on a user to view/edit
   */
  async clickUser(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await row.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Edit a user
   */
  async editUser(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await row.locator('button').filter({ hasText: /edit/i }).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Delete a user
   */
  async deleteUser(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await row.locator('button').filter({ hasText: /delete/i }).click();

    // Confirm deletion
    await this.confirmDialog.waitFor({ state: 'visible' });
    await this.confirmButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle user enabled state
   */
  async toggleUserEnabled(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await row.locator('[role="switch"], input[type="checkbox"]').click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Update user password
   */
  async updatePassword(username: string, newPassword: string): Promise<void> {
    await this.editUser(username);
    await flutterFill(this.page, this.passwordInput, newPassword);
    await this.submitButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for users list to load
   */
  async waitForList(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Wait for success message
   */
  async waitForSuccess(): Promise<void> {
    await this.successMessage.waitFor({ state: 'visible', timeout: 5000 });
  }

  /**
   * Wait for error message
   */
  async waitForError(): Promise<void> {
    await this.errorMessage.waitFor({ state: 'visible', timeout: 5000 });
  }

  /**
   * Assert user exists in list
   */
  async assertUserInList(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await expect(row).toBeVisible();
  }

  /**
   * Assert user does not exist in list
   */
  async assertUserNotInList(username: string): Promise<void> {
    const row = this.getUserRow(username);
    await expect(row).not.toBeVisible();
  }

  /**
   * Get user count
   */
  async getUserCount(): Promise<number> {
    const rows = this.userTable.locator('tr, [role="row"]').filter({
      has: this.page.locator('td, [role="cell"]')
    });
    return rows.count();
  }

  /**
   * Get user role
   */
  async getUserRole(username: string): Promise<string> {
    const row = this.getUserRow(username);
    const roleText = await row.textContent();
    if (roleText?.toLowerCase().includes('admin')) return 'admin';
    if (roleText?.toLowerCase().includes('operator')) return 'operator';
    return 'unknown';
  }

  /**
   * Check if user is enabled
   */
  async isUserEnabled(username: string): Promise<boolean> {
    const row = this.getUserRow(username);
    const toggle = row.locator('[role="switch"], input[type="checkbox"]');
    return toggle.isChecked().catch(() => false);
  }
}
