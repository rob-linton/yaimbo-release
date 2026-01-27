import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Tenants management screens.
 */
export class TenantsPage {
  readonly page: Page;

  // List view elements
  readonly createButton: Locator;
  readonly searchInput: Locator;
  readonly statusFilter: Locator;
  readonly tenantTable: Locator;
  readonly loadingIndicator: Locator;
  readonly emptyState: Locator;

  // Create/Edit form elements
  readonly tenantIdInput: Locator;
  readonly passwordInput: Locator;
  readonly confirmPasswordInput: Locator;
  readonly emailInput: Locator;
  readonly companyNameInput: Locator;
  readonly quotaPresetSelect: Locator;
  readonly submitButton: Locator;
  readonly cancelButton: Locator;

  // Detail view elements
  readonly tenantTitle: Locator;
  readonly enabledToggle: Locator;
  readonly statusBadge: Locator;
  readonly deleteButton: Locator;
  readonly editButton: Locator;

  // Tabs in detail view
  readonly overviewTab: Locator;
  readonly domainsTab: Locator;
  readonly routesTab: Locator;
  readonly usersTab: Locator;
  readonly settingsTab: Locator;

  // Dialogs
  readonly confirmDialog: Locator;
  readonly confirmButton: Locator;
  readonly cancelDialogButton: Locator;

  // Notifications
  readonly successMessage: Locator;
  readonly errorMessage: Locator;

  constructor(page: Page) {
    this.page = page;

    // List view - use Flutter semantics identifiers only
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.createButton = page.locator('[flt-semantics-identifier="tenants-create-button"]');
    this.searchInput = page.locator('[flt-semantics-identifier="tenants-search-input"]');
    this.statusFilter = page.locator('[flt-semantics-identifier="tenants-status-filter"]');
    this.tenantTable = page.locator('[flt-semantics-identifier="tenants-table"]');
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]');
    this.emptyState = page.locator('[flt-semantics-identifier="empty-state"]');

    // Create/Edit form
    this.tenantIdInput = page.locator('[flt-semantics-identifier="tenant-id-input"]');
    this.passwordInput = page.locator('[flt-semantics-identifier="tenant-password-input"]');
    this.confirmPasswordInput = page.locator('[flt-semantics-identifier="tenant-confirm-password-input"]');
    this.emailInput = page.locator('[flt-semantics-identifier="tenant-email-input"]');
    this.companyNameInput = page.locator('[flt-semantics-identifier="tenant-company-name-input"]');
    this.quotaPresetSelect = page.locator('[flt-semantics-identifier="tenant-quota-preset-select"]');
    this.submitButton = page.locator('[flt-semantics-identifier="tenant-submit-button"]');
    this.cancelButton = page.locator('[flt-semantics-identifier="tenant-cancel-button"]');

    // Detail view
    this.tenantTitle = page.locator('[flt-semantics-identifier="tenant-title"]');
    this.enabledToggle = page.locator('[flt-semantics-identifier="tenant-enabled-toggle"]');
    this.statusBadge = page.locator('[flt-semantics-identifier="tenant-status-badge"]');
    this.deleteButton = page.locator('[flt-semantics-identifier="tenant-delete-button"]');
    this.editButton = page.locator('[flt-semantics-identifier="tenant-edit-button"]');

    // Tabs
    this.overviewTab = page.locator('[flt-semantics-identifier="tenant-tab-overview"]');
    this.domainsTab = page.locator('[flt-semantics-identifier="tenant-tab-domains"]');
    this.routesTab = page.locator('[flt-semantics-identifier="tenant-tab-routes"]');
    this.usersTab = page.locator('[flt-semantics-identifier="tenant-tab-users"]');
    this.settingsTab = page.locator('[flt-semantics-identifier="tenant-tab-settings"]');

    // Dialogs
    this.confirmDialog = page.locator('[flt-semantics-identifier="confirm-dialog"]');
    this.confirmButton = page.locator('[flt-semantics-identifier="confirm-button"]');
    this.cancelDialogButton = page.locator('[flt-semantics-identifier="cancel-dialog-button"]');

    // Notifications
    this.successMessage = page.locator('[flt-semantics-identifier="success-message"]');
    this.errorMessage = page.locator('[flt-semantics-identifier="error-message"]');
  }

  /**
   * Navigate to tenants list
   */
  async goto(): Promise<void> {
    await this.page.goto('/tenants');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Navigate to tenant create page
   */
  async gotoCreate(): Promise<void> {
    await this.page.goto('/tenants/create');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Navigate to tenant detail page
   */
  async gotoDetail(tenantId: string): Promise<void> {
    await this.page.goto(`/tenants/${tenantId}`);
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for tenant list to load
   */
  async waitForList(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Click the create button
   */
  async clickCreate(): Promise<void> {
    await this.createButton.click();
    await this.page.waitForURL('/tenants/create');
  }

  /**
   * Search for a tenant
   */
  async search(query: string): Promise<void> {
    await flutterFill(this.page, this.searchInput, query);
    // Wait for debounce
    await this.page.waitForTimeout(500);
  }

  /**
   * Get tenant row by ID
   */
  getTenantRow(tenantId: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="tenant-row-${tenantId}"]`);
  }

  /**
   * Click on a tenant to view details
   */
  async clickTenant(tenantId: string): Promise<void> {
    const row = this.getTenantRow(tenantId);
    await row.click();
    await this.page.waitForURL(`/tenants/${tenantId}`);
  }

  /**
   * Create a new tenant
   */
  async createTenant(data: {
    id: string;
    password: string;
    email?: string;
    companyName?: string;
  }): Promise<void> {
    await flutterFill(this.page, this.tenantIdInput, data.id);
    await flutterFill(this.page, this.passwordInput, data.password);

    if (data.email) {
      await flutterFill(this.page, this.emailInput, data.email);
    }
    if (data.companyName) {
      await flutterFill(this.page, this.companyNameInput, data.companyName);
    }

    await this.submitButton.click();
  }

  /**
   * Delete a tenant (from detail view)
   */
  async deleteTenant(): Promise<void> {
    await this.deleteButton.click();

    // Confirm deletion
    await this.confirmDialog.waitFor({ state: 'visible' });
    await this.confirmButton.click();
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
   * Get error message text
   */
  async getErrorMessage(): Promise<string> {
    return await this.errorMessage.textContent() || '';
  }

  /**
   * Assert tenant exists in list
   */
  async assertTenantInList(tenantId: string): Promise<void> {
    const row = this.getTenantRow(tenantId);
    await expect(row).toBeVisible();
  }

  /**
   * Assert tenant does not exist in list
   */
  async assertTenantNotInList(tenantId: string): Promise<void> {
    const row = this.getTenantRow(tenantId);
    await expect(row).not.toBeVisible();
  }

  /**
   * Assert on tenant detail page
   */
  async assertOnDetailPage(tenantId: string): Promise<void> {
    await expect(this.page).toHaveURL(`/tenants/${tenantId}`);
  }

  /**
   * Count tenants in list
   */
  async getTenantCount(): Promise<number> {
    const rows = this.page.locator('[flt-semantics-identifier^="tenant-row-"], tr[data-tenant-id], [role="row"]').filter({
      has: this.page.locator('td, [role="cell"]')
    });
    return await rows.count();
  }
}
