import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Dashboard/Metrics Screen.
 */
export class DashboardPage {
  readonly page: Page;

  // Header elements
  readonly tenantSelector: Locator;
  readonly timeframeSelector: Locator;
  readonly refreshButton: Locator;

  // Connection status
  readonly connectionStatus: Locator;
  readonly wsConnected: Locator;
  readonly wsDisconnected: Locator;

  // Metric cards
  readonly rpsCard: Locator;
  readonly latencyCard: Locator;
  readonly errorRateCard: Locator;
  readonly connectionsCard: Locator;

  // Charts
  readonly rpsChart: Locator;
  readonly latencyChart: Locator;
  readonly statusCodesChart: Locator;

  // Metric values
  readonly currentRps: Locator;
  readonly currentLatency: Locator;
  readonly currentErrorRate: Locator;
  readonly currentConnections: Locator;

  // Sidebar navigation
  readonly sidebar: Locator;
  readonly dashboardLink: Locator;
  readonly tenantsLink: Locator;
  readonly domainsLink: Locator;
  readonly routesLink: Locator;
  readonly metricsLink: Locator;
  readonly securityLink: Locator;
  readonly settingsLink: Locator;

  constructor(page: Page) {
    this.page = page;

    // Header - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.tenantSelector = page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      page.locator('select, [role="combobox"]').first()
    );
    this.timeframeSelector = page.locator('[flt-semantics-identifier="timeframe-selector"]').or(
      page.locator('button:has-text("1m"), button:has-text("5m"), button:has-text("15m")').first()
    );
    this.refreshButton = page.locator('[flt-semantics-identifier="refresh-button"]').or(
      page.locator('button').filter({ has: page.locator('svg, .icon') }).filter({ hasText: '' })
    );

    // Connection status
    this.connectionStatus = page.locator('[flt-semantics-identifier="connection-status"]');
    this.wsConnected = page.locator('[flt-semantics-identifier="ws-connected"]').or(
      page.locator('text=Connected').or(page.locator('.connected'))
    );
    this.wsDisconnected = page.locator('[flt-semantics-identifier="ws-disconnected"]').or(
      page.locator('text=Disconnected').or(page.locator('.disconnected'))
    );

    // Metric cards
    this.rpsCard = page.locator('[flt-semantics-identifier="rps-card"]').or(
      page.locator('.card, .metric-card').filter({ hasText: /RPS|Requests/i })
    );
    this.latencyCard = page.locator('[flt-semantics-identifier="latency-card"]').or(
      page.locator('.card, .metric-card').filter({ hasText: /Latency|Response/i })
    );
    this.errorRateCard = page.locator('[flt-semantics-identifier="error-rate-card"]').or(
      page.locator('.card, .metric-card').filter({ hasText: /Error/i })
    );
    this.connectionsCard = page.locator('[flt-semantics-identifier="connections-card"]').or(
      page.locator('.card, .metric-card').filter({ hasText: /Connection/i })
    );

    // Charts
    this.rpsChart = page.locator('[flt-semantics-identifier="rps-chart"]').or(
      page.locator('canvas, svg').first()
    );
    this.latencyChart = page.locator('[flt-semantics-identifier="latency-chart"]');
    this.statusCodesChart = page.locator('[flt-semantics-identifier="status-codes-chart"]');

    // Metric values
    this.currentRps = page.locator('[flt-semantics-identifier="current-rps"]');
    this.currentLatency = page.locator('[flt-semantics-identifier="current-latency"]');
    this.currentErrorRate = page.locator('[flt-semantics-identifier="current-error-rate"]');
    this.currentConnections = page.locator('[flt-semantics-identifier="current-connections"]');

    // Sidebar
    this.sidebar = page.locator('[flt-semantics-identifier="sidebar"]').or(
      page.locator('nav, aside').first()
    );
    this.dashboardLink = page.locator('[flt-semantics-identifier="nav-dashboard"]').or(
      page.locator('a[href="/"], a:has-text("Dashboard")')
    );
    this.tenantsLink = page.locator('[flt-semantics-identifier="nav-tenants"]').or(
      page.locator('a[href="/tenants"], a:has-text("Tenants")')
    );
    this.domainsLink = page.locator('[flt-semantics-identifier="nav-domains"]').or(
      page.locator('a[href="/domains"], a:has-text("Domains")')
    );
    this.routesLink = page.locator('[flt-semantics-identifier="nav-routes"]').or(
      page.locator('a[href="/routes"], a:has-text("Routes")')
    );
    this.metricsLink = page.locator('[flt-semantics-identifier="nav-metrics"]').or(
      page.locator('a[href="/metrics"], a:has-text("Metrics")')
    );
    this.securityLink = page.locator('[flt-semantics-identifier="nav-security"]').or(
      page.locator('a:has-text("Security"), a:has-text("WAF")')
    );
    this.settingsLink = page.locator('[flt-semantics-identifier="nav-settings"]').or(
      page.locator('a[href="/settings"], a:has-text("Settings")')
    );
  }

  /**
   * Navigate to the dashboard
   */
  async goto(): Promise<void> {
    await this.page.goto('/');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for dashboard to fully load
   */
  async waitForLoad(): Promise<void> {
    // Wait for either a chart or metric card to be visible
    await this.page.waitForSelector(
      '[flt-semantics-identifier="rps-chart"], [flt-semantics-identifier="rps-card"], canvas, .metric-card',
      { state: 'visible', timeout: 10000 }
    );
  }

  /**
   * Wait for WebSocket connection
   */
  async waitForWebSocketConnection(): Promise<void> {
    await this.wsConnected.waitFor({ state: 'visible', timeout: 10000 });
  }

  /**
   * Select a timeframe
   */
  async selectTimeframe(timeframe: '1m' | '2m' | '5m' | '15m'): Promise<void> {
    const button = this.page.locator(`button:has-text("${timeframe}")`);
    await button.click();
  }

  /**
   * Navigate to tenants page
   */
  async navigateToTenants(): Promise<void> {
    await this.tenantsLink.click();
    await this.page.waitForURL('/tenants');
  }

  /**
   * Navigate to domains page
   */
  async navigateToDomains(): Promise<void> {
    await this.domainsLink.click();
    await this.page.waitForURL('/domains');
  }

  /**
   * Navigate to routes page
   */
  async navigateToRoutes(): Promise<void> {
    await this.routesLink.click();
    await this.page.waitForURL('/routes');
  }

  /**
   * Navigate to settings page
   */
  async navigateToSettings(): Promise<void> {
    await this.settingsLink.click();
    await this.page.waitForURL('/settings');
  }

  /**
   * Get current RPS value
   */
  async getRpsValue(): Promise<string> {
    const text = await this.currentRps.textContent();
    return text || '0';
  }

  /**
   * Get current latency value
   */
  async getLatencyValue(): Promise<string> {
    const text = await this.currentLatency.textContent();
    return text || '0';
  }

  /**
   * Assert dashboard is displayed
   */
  async assertDashboardDisplayed(): Promise<void> {
    await expect(this.page).toHaveURL('/');
    // Check for some dashboard content
    const hasContent = await this.rpsCard.isVisible().catch(() => false) ||
                       await this.page.locator('text=Dashboard').isVisible().catch(() => false);
    expect(hasContent).toBeTruthy();
  }

  /**
   * Assert charts are rendered
   */
  async assertChartsRendered(): Promise<void> {
    // At least one chart should be visible
    const chartVisible = await this.rpsChart.isVisible().catch(() => false) ||
                         await this.page.locator('canvas').first().isVisible().catch(() => false);
    expect(chartVisible).toBeTruthy();
  }
}
