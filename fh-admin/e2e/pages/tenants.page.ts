import { Page, Locator, expect } from '@playwright/test';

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

    // List view - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.createButton = page.locator('[flt-semantics-identifier="tenants-create-button"]').or(
      page.locator('button:has-text("Create Tenant")').or(page.locator('button:has-text("Add Tenant")'))
    );
    this.searchInput = page.locator('[flt-semantics-identifier="tenants-search-input"]').or(
      page.locator('input[placeholder*="Search"]').or(page.locator('input[type="search"]'))
    );
    this.statusFilter = page.locator('[flt-semantics-identifier="tenants-status-filter"]').or(
      page.locator('select').filter({ hasText: /status|all/i })
    );
    this.tenantTable = page.locator('[flt-semantics-identifier="tenants-table"]').or(
      page.locator('table, [role="table"]')
    );
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]').or(
      page.locator('.loading, [role="progressbar"]')
    );
    this.emptyState = page.locator('[flt-semantics-identifier="empty-state"]').or(
      page.locator('text=No tenants').or(page.locator('text=Create your first'))
    );

    // Create/Edit form
    this.tenantIdInput = page.locator('[data-testid="tenant-id-input"]').or(
      page.locator('input[name="id"]').or(page.locator('input').filter({ hasText: '' }).first())
    );
    this.passwordInput = page.locator('[data-testid="tenant-password-input"]').or(
      page.locator('input[type="password"]').first()
    );
    this.confirmPasswordInput = page.locator('[data-testid="tenant-confirm-password-input"]').or(
      page.locator('input[type="password"]').nth(1)
    );
    this.emailInput = page.locator('[data-testid="tenant-email-input"]').or(
      page.locator('input[type="email"]')
    );
    this.companyNameInput = page.locator('[data-testid="tenant-company-name-input"]').or(
      page.locator('input[name="company_name"]')
    );
    this.quotaPresetSelect = page.locator('[data-testid="tenant-quota-preset-select"]').or(
      page.locator('select').filter({ hasText: /preset|plan/i })
    );
    this.submitButton = page.locator('[data-testid="tenant-submit-button"]').or(
      page.locator('button[type="submit"]').or(page.locator('button:has-text("Create"), button:has-text("Save")'))
    );
    this.cancelButton = page.locator('[data-testid="tenant-cancel-button"]').or(
      page.locator('button:has-text("Cancel")')
    );

    // Detail view
    this.tenantTitle = page.locator('[data-testid="tenant-title"]').or(
      page.locator('h1, h2').first()
    );
    this.enabledToggle = page.locator('[data-testid="tenant-enabled-toggle"]').or(
      page.locator('input[type="checkbox"]').filter({ hasText: /enabled/i })
    );
    this.statusBadge = page.locator('[data-testid="tenant-status-badge"]').or(
      page.locator('.badge, .chip').filter({ hasText: /active|suspended|pending/i })
    );
    this.deleteButton = page.locator('[data-testid="tenant-delete-button"]').or(
      page.locator('button:has-text("Delete")')
    );
    this.editButton = page.locator('[data-testid="tenant-edit-button"]').or(
      page.locator('button:has-text("Edit")')
    );

    // Tabs
    this.overviewTab = page.locator('[data-testid="tenant-tab-overview"]').or(
      page.locator('button:has-text("Overview"), a:has-text("Overview")')
    );
    this.domainsTab = page.locator('[data-testid="tenant-tab-domains"]').or(
      page.locator('button:has-text("Domains"), a:has-text("Domains")')
    );
    this.routesTab = page.locator('[data-testid="tenant-tab-routes"]').or(
      page.locator('button:has-text("Routes"), a:has-text("Routes")')
    );
    this.usersTab = page.locator('[data-testid="tenant-tab-users"]').or(
      page.locator('button:has-text("Users"), a:has-text("Users")')
    );
    this.settingsTab = page.locator('[data-testid="tenant-tab-settings"]').or(
      page.locator('button:has-text("Settings"), a:has-text("Settings")')
    );

    // Dialogs
    this.confirmDialog = page.locator('[data-testid="confirm-dialog"]').or(
      page.locator('[role="dialog"], .dialog, .modal')
    );
    this.confirmButton = page.locator('[data-testid="confirm-button"]').or(
      page.locator('button:has-text("Confirm"), button:has-text("Yes"), button:has-text("Delete")')
    );
    this.cancelDialogButton = page.locator('[data-testid="cancel-dialog-button"]').or(
      page.locator('button:has-text("Cancel"), button:has-text("No")')
    );

    // Notifications
    this.successMessage = page.locator('[data-testid="success-message"]').or(
      page.locator('.success, [role="alert"]').filter({ hasText: /success|created|updated|deleted/i })
    );
    this.errorMessage = page.locator('[data-testid="error-message"]').or(
      page.locator('.error, [role="alert"]').filter({ hasText: /error|failed/i })
    );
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
    await this.searchInput.fill(query);
    // Wait for debounce
    await this.page.waitForTimeout(500);
  }

  /**
   * Get tenant row by ID
   */
  getTenantRow(tenantId: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="tenant-row-${tenantId}"]`).or(
      this.page.locator(`tr:has-text("${tenantId}"), [role="row"]:has-text("${tenantId}")`)
    );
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
    await this.tenantIdInput.fill(data.id);
    await this.passwordInput.fill(data.password);

    if (data.email) {
      await this.emailInput.fill(data.email);
    }
    if (data.companyName) {
      await this.companyNameInput.fill(data.companyName);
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
