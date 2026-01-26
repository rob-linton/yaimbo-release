import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Routes management screen.
 */
export class RoutesPage {
  readonly page: Page;

  // List view elements
  readonly createButton: Locator;
  readonly searchInput: Locator;
  readonly tenantFilter: Locator;
  readonly routeTable: Locator;
  readonly loadingIndicator: Locator;
  readonly emptyState: Locator;

  // Create/Edit form elements
  readonly routeIdInput: Locator;
  readonly hostInput: Locator;
  readonly pathPrefixInput: Locator;
  readonly upstreamInput: Locator;
  readonly addUpstreamButton: Locator;
  readonly priorityInput: Locator;
  readonly enabledToggle: Locator;
  readonly healthCheckPathInput: Locator;
  readonly healthCheckIntervalInput: Locator;
  readonly submitButton: Locator;
  readonly cancelButton: Locator;

  // Upstream configuration
  readonly upstreamList: Locator;
  readonly upstreamUrlInput: Locator;
  readonly upstreamWeightInput: Locator;
  readonly removeUpstreamButton: Locator;

  // Route row elements
  readonly editButton: Locator;
  readonly deleteButton: Locator;
  readonly healthStatusBadge: Locator;

  // Dialogs
  readonly confirmDialog: Locator;
  readonly confirmButton: Locator;

  // Notifications
  readonly successMessage: Locator;
  readonly errorMessage: Locator;

  constructor(page: Page) {
    this.page = page;

    // List view - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.createButton = page.locator('[flt-semantics-identifier="routes-create-button"]').or(
      page.locator('button:has-text("Create Route")').or(page.locator('button:has-text("Add Route")'))
    );
    this.searchInput = page.locator('[flt-semantics-identifier="routes-search-input"]').or(
      page.locator('input[placeholder*="Search"]')
    );
    this.tenantFilter = page.locator('[flt-semantics-identifier="routes-tenant-filter"]').or(
      page.locator('select').filter({ hasText: /tenant/i })
    );
    this.routeTable = page.locator('[flt-semantics-identifier="routes-table"]').or(
      page.locator('table, [role="table"]')
    );
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]').or(
      page.locator('.loading, [role="progressbar"]')
    );
    this.emptyState = page.locator('[flt-semantics-identifier="empty-state"]').or(
      page.locator('text=No routes').or(page.locator('text=Create your first'))
    );

    // Create/Edit form
    this.routeIdInput = page.locator('[data-testid="route-id-input"]').or(
      page.locator('input[name="id"]')
    );
    this.hostInput = page.locator('[data-testid="route-host-input"]').or(
      page.locator('input[name="host"]').or(page.locator('input[placeholder*="host"]'))
    );
    this.pathPrefixInput = page.locator('[data-testid="route-path-prefix-input"]').or(
      page.locator('input[name="path_prefix"]').or(page.locator('input[placeholder*="path"]'))
    );
    this.upstreamInput = page.locator('[data-testid="route-upstream-input"]').or(
      page.locator('input[name="upstream"]').or(page.locator('input[placeholder*="upstream"]'))
    );
    this.addUpstreamButton = page.locator('[data-testid="add-upstream-button"]').or(
      page.locator('button:has-text("Add Upstream")')
    );
    this.priorityInput = page.locator('[data-testid="route-priority-input"]').or(
      page.locator('input[name="priority"]').or(page.locator('input[type="number"]'))
    );
    this.enabledToggle = page.locator('[data-testid="route-enabled-toggle"]').or(
      page.locator('input[type="checkbox"]').filter({ hasText: /enabled/i })
    );
    this.healthCheckPathInput = page.locator('[data-testid="route-health-check-path-input"]').or(
      page.locator('input[name="health_check_path"]')
    );
    this.healthCheckIntervalInput = page.locator('[data-testid="route-health-check-interval-input"]').or(
      page.locator('input[name="health_check_interval"]')
    );
    this.submitButton = page.locator('[data-testid="route-submit-button"]').or(
      page.locator('button[type="submit"]').or(page.locator('button:has-text("Create"), button:has-text("Save")'))
    );
    this.cancelButton = page.locator('[data-testid="route-cancel-button"]').or(
      page.locator('button:has-text("Cancel")')
    );

    // Upstream configuration
    this.upstreamList = page.locator('[data-testid="upstream-list"]').or(
      page.locator('.upstream-list, .upstreams')
    );
    this.upstreamUrlInput = page.locator('[data-testid="upstream-url-input"]').or(
      page.locator('input[placeholder*="URL"]')
    );
    this.upstreamWeightInput = page.locator('[data-testid="upstream-weight-input"]').or(
      page.locator('input[placeholder*="weight"]')
    );
    this.removeUpstreamButton = page.locator('[data-testid="remove-upstream-button"]').or(
      page.locator('button:has-text("Remove")')
    );

    // Route actions
    this.editButton = page.locator('[data-testid="route-edit-button"]').or(
      page.locator('button:has-text("Edit")')
    );
    this.deleteButton = page.locator('[data-testid="route-delete-button"]').or(
      page.locator('button:has-text("Delete")')
    );
    this.healthStatusBadge = page.locator('[data-testid="route-health-status"]').or(
      page.locator('.badge, .chip').filter({ hasText: /healthy|unhealthy|unknown/i })
    );

    // Dialogs
    this.confirmDialog = page.locator('[data-testid="confirm-dialog"]').or(
      page.locator('[role="dialog"], .dialog, .modal')
    );
    this.confirmButton = page.locator('[data-testid="confirm-button"]').or(
      page.locator('button:has-text("Confirm"), button:has-text("Yes"), button:has-text("Delete")')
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
   * Navigate to routes list
   */
  async goto(): Promise<void> {
    await this.page.goto('/routes');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Navigate to create route page
   */
  async gotoCreate(): Promise<void> {
    await this.page.goto('/routes/edit');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Navigate to route detail page
   */
  async gotoDetail(tenantId: string, routeId: string): Promise<void> {
    await this.page.goto(`/routes/${tenantId}/${routeId}`);
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for route list to load
   */
  async waitForList(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Get route row by route ID
   */
  getRouteRow(routeId: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="route-row-${routeId}"]`).or(
      this.page.locator(`tr:has-text("${routeId}"), [role="row"]:has-text("${routeId}")`)
    );
  }

  /**
   * Click create button
   */
  async clickCreate(): Promise<void> {
    await this.createButton.click();
  }

  /**
   * Create a new route
   */
  async createRoute(data: {
    id?: string;
    host: string;
    pathPrefix: string;
    upstream: string;
    priority?: number;
    enabled?: boolean;
    healthCheckPath?: string;
  }): Promise<void> {
    if (data.id) {
      await this.routeIdInput.fill(data.id);
    }
    await this.hostInput.fill(data.host);
    await this.pathPrefixInput.fill(data.pathPrefix);
    await this.upstreamInput.fill(data.upstream);

    if (data.priority !== undefined) {
      await this.priorityInput.fill(data.priority.toString());
    }

    if (data.enabled === false) {
      await this.enabledToggle.uncheck();
    }

    if (data.healthCheckPath) {
      await this.healthCheckPathInput.fill(data.healthCheckPath);
    }

    await this.submitButton.click();
  }

  /**
   * Edit an existing route
   */
  async editRoute(routeId: string): Promise<void> {
    const row = this.getRouteRow(routeId);
    await row.locator('[data-testid="route-edit-button"], button:has-text("Edit")').click();
  }

  /**
   * Delete a route
   */
  async deleteRoute(routeId: string): Promise<void> {
    const row = this.getRouteRow(routeId);
    await row.locator('[data-testid="route-delete-button"], button:has-text("Delete")').click();

    // Confirm deletion
    await this.confirmDialog.waitFor({ state: 'visible' });
    await this.confirmButton.click();
  }

  /**
   * Add an additional upstream
   */
  async addUpstream(url: string, weight?: number): Promise<void> {
    await this.addUpstreamButton.click();

    const lastUrlInput = this.upstreamUrlInput.last();
    await lastUrlInput.fill(url);

    if (weight !== undefined) {
      const lastWeightInput = this.upstreamWeightInput.last();
      await lastWeightInput.fill(weight.toString());
    }
  }

  /**
   * Search for a route
   */
  async search(query: string): Promise<void> {
    await this.searchInput.fill(query);
    await this.page.waitForTimeout(500);
  }

  /**
   * Filter by tenant
   */
  async filterByTenant(tenantId: string): Promise<void> {
    await this.tenantFilter.selectOption(tenantId);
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
   * Assert route exists in list
   */
  async assertRouteInList(routeId: string): Promise<void> {
    const row = this.getRouteRow(routeId);
    await expect(row).toBeVisible();
  }

  /**
   * Assert route does not exist in list
   */
  async assertRouteNotInList(routeId: string): Promise<void> {
    const row = this.getRouteRow(routeId);
    await expect(row).not.toBeVisible();
  }

  /**
   * Count routes in list
   */
  async getRouteCount(): Promise<number> {
    const rows = this.page.locator('[flt-semantics-identifier^="route-row-"], tr[data-route-id], [role="row"]').filter({
      has: this.page.locator('td, [role="cell"]')
    });
    return await rows.count();
  }
}
