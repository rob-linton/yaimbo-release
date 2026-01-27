import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Metrics/Connections screens.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class MetricsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/metrics');
    await this.page.waitForLoadState('networkidle');
  }

  async gotoConnections(): Promise<void> {
    await this.page.goto('/connections');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Metrics').or(this.page.locator('text=Dashboard')).first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Timeframe selector
  get timeframe1m(): Locator {
    return this.page.locator('text=1m').or(this.page.locator('text=1 min'));
  }

  get timeframe2m(): Locator {
    return this.page.locator('text=2m').or(this.page.locator('text=2 min'));
  }

  get timeframe5m(): Locator {
    return this.page.locator('text=5m').or(this.page.locator('text=5 min'));
  }

  get timeframe15m(): Locator {
    return this.page.locator('text=15m').or(this.page.locator('text=15 min'));
  }

  // Metric cards
  get rpsCard(): Locator {
    return this.page.locator('text=RPS').first().locator('..');
  }

  get latencyCard(): Locator {
    return this.page.locator('text=Latency').first().locator('..');
  }

  get connectionsCard(): Locator {
    return this.page.locator('text=Connections').first().locator('..');
  }

  get errorsCard(): Locator {
    return this.page.locator('text=Errors').first().locator('..');
  }

  get bytesInCard(): Locator {
    return this.page.locator('text=Bytes In').or(this.page.locator('text=Traffic In')).first().locator('..');
  }

  get bytesOutCard(): Locator {
    return this.page.locator('text=Bytes Out').or(this.page.locator('text=Traffic Out')).first().locator('..');
  }

  // Charts
  get rpsChart(): Locator {
    return this.page.locator('[flt-semantics-identifier="rps-chart"]').or(
      this.page.locator('canvas').first()
    );
  }

  get latencyChart(): Locator {
    return this.page.locator('[flt-semantics-identifier="latency-chart"]').or(
      this.page.locator('canvas').nth(1)
    );
  }

  // Status codes breakdown
  get statusCodesPanel(): Locator {
    return this.page.locator('text=Status Codes').or(this.page.locator('text=Response Codes')).locator('..');
  }

  // Recent errors panel
  get recentErrorsPanel(): Locator {
    return this.page.locator('text=Recent Errors').first().locator('..');
  }

  // Connection profiles table
  get connectionProfilesTable(): Locator {
    return this.page.locator('[flt-semantics-identifier="connection-profiles"]').or(
      this.page.locator('table').first()
    );
  }

  // IP search in connections
  get ipSearchInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="ip-search"]').or(
      this.page.locator('text=Search').locator('..').locator('input')
    );
  }

  // Sort options
  get sortByRequests(): Locator {
    return this.page.locator('text=Requests').first();
  }

  get sortByErrors(): Locator {
    return this.page.locator('text=Errors').first();
  }

  get sortByBandwidth(): Locator {
    return this.page.locator('text=Bandwidth').first();
  }

  // Pagination
  get nextPageButton(): Locator {
    return this.page.locator('button').filter({ hasText: /next|→|>/i });
  }

  get prevPageButton(): Locator {
    return this.page.locator('button').filter({ hasText: /prev|←|</i });
  }

  // Block IP button (in connection profile row)
  getBlockIpButton(ip: string): Locator {
    return this.page.locator(`text=${ip}`).locator('..').locator('button').filter({ hasText: /block/i });
  }

  // WebSocket status indicator
  get wsConnectedIndicator(): Locator {
    return this.page.locator('text=Connected').or(this.page.locator('[flt-semantics-identifier="ws-connected"]'));
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('[flt-semantics-identifier="loading"]').or(
      this.page.locator('role=progressbar')
    );
  }

  // Actions

  /**
   * Select a tenant (super admin only)
   */
  async selectTenant(tenantId: string): Promise<void> {
    await this.tenantSelector.click();
    await this.page.locator(`text=${tenantId}`).click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Select timeframe
   */
  async selectTimeframe(timeframe: '1m' | '2m' | '5m' | '15m'): Promise<void> {
    switch (timeframe) {
      case '1m':
        await this.timeframe1m.click();
        break;
      case '2m':
        await this.timeframe2m.click();
        break;
      case '5m':
        await this.timeframe5m.click();
        break;
      case '15m':
        await this.timeframe15m.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Search for an IP in connections
   */
  async searchIp(ip: string): Promise<void> {
    await flutterFill(this.page, this.ipSearchInput, ip);
    await this.page.waitForTimeout(500);
  }

  /**
   * Block an IP from connections page
   */
  async blockIp(ip: string): Promise<void> {
    await this.getBlockIpButton(ip).click();
    // Confirm dialog if present
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Block'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Go to next page of connections
   */
  async nextPage(): Promise<void> {
    await this.nextPageButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Go to previous page of connections
   */
  async prevPage(): Promise<void> {
    await this.prevPageButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Sort connections by field
   */
  async sortBy(field: 'requests' | 'errors' | 'bandwidth'): Promise<void> {
    switch (field) {
      case 'requests':
        await this.sortByRequests.click();
        break;
      case 'errors':
        await this.sortByErrors.click();
        break;
      case 'bandwidth':
        await this.sortByBandwidth.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=Metrics, text=RPS, text=Latency, text=Connections', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
  }

  /**
   * Wait for WebSocket connection
   */
  async waitForWebSocketConnection(): Promise<void> {
    try {
      await this.wsConnectedIndicator.waitFor({ state: 'visible', timeout: 5000 });
    } catch {
      // WS indicator may not exist - just wait for page to be stable
      await this.page.waitForLoadState('networkidle');
    }
  }

  /**
   * Assert metrics page is displayed
   */
  async assertMetricsDisplayed(): Promise<void> {
    const hasMetrics = await this.page.locator('text=RPS').or(this.page.locator('text=Metrics')).first().isVisible();
    expect(hasMetrics).toBeTruthy();
  }

  /**
   * Assert charts are rendered
   */
  async assertChartsRendered(): Promise<void> {
    const hasCharts = await this.page.locator('canvas, svg, [flt-semantics-identifier*="chart"]').first().isVisible({ timeout: 5000 }).catch(() => false);
    expect(hasCharts).toBeTruthy();
  }

  /**
   * Get RPS value from card
   */
  async getRpsValue(): Promise<number> {
    const text = await this.rpsCard.textContent();
    const match = text?.match(/(\d+(?:\.\d+)?)/);
    return match ? parseFloat(match[1]) : 0;
  }

  /**
   * Get connections count from card
   */
  async getConnectionsCount(): Promise<number> {
    const text = await this.connectionsCard.textContent();
    const match = text?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Get error count from card
   */
  async getErrorsCount(): Promise<number> {
    const text = await this.errorsCard.textContent();
    const match = text?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Get connection profile rows
   */
  async getConnectionProfileCount(): Promise<number> {
    const rows = this.connectionProfilesTable.locator('tr, [role="row"]');
    return rows.count();
  }
}
