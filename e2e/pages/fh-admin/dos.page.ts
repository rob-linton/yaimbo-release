import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the DoS Protection screen.
 *
 * NOTE: The DoS protection screen auto-saves changes on field blur/Enter.
 * There is no explicit Save button.
 *
 * Uses Semantics-based locators for Flutter Web accessibility.
 */
export class DosPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/dos-protection');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title - look for the page heading
  get pageTitle(): Locator {
    return this.page.getByText('DoS Protection', { exact: false }).first();
  }

  // Threat Level card - visible in the UI
  get threatLevel(): Locator {
    return this.page.getByText('Threat Level').first();
  }

  // Mode buttons - using Flutter Semantics identifiers (dos-mode-off, dos-mode-warn, etc.)
  get modeOff(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-off"]');
  }

  get modeWarn(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-warn"]');
  }

  get modeThrottle(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-throttle"]');
  }

  get modeBlock(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-block"]');
  }

  // Protection enabled switch - using Flutter Semantics identifier
  get protectionEnabledSwitch(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-protection-enabled"]');
  }

  // Feature toggle switches - using Flutter Semantics identifiers
  get adaptiveSwitch(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-adaptive_enabled"]');
  }

  get slowlorisSwitch(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-slowloris_enabled"]');
  }

  get ddosDetectionSwitch(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-ddos_detection_enabled"]');
  }

  // Stats display
  get blockedIpsCount(): Locator {
    return this.page.getByText('Blocked IPs').first();
  }

  get totalBlockedCount(): Locator {
    return this.page.getByText('Total Blocked').first();
  }

  get totalThrottledCount(): Locator {
    return this.page.getByText('Total Throttled').first();
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('role=progressbar');
  }

  // Actions

  /**
   * Set DoS mode by clicking the mode button
   */
  async setMode(mode: 'off' | 'warn' | 'throttle' | 'block'): Promise<void> {
    let modeButton: Locator;
    switch (mode) {
      case 'off':
        modeButton = this.modeOff;
        break;
      case 'warn':
        modeButton = this.modeWarn;
        break;
      case 'throttle':
        modeButton = this.modeThrottle;
        break;
      case 'block':
        modeButton = this.modeBlock;
        break;
    }
    await modeButton.click();
    // Wait for auto-save
    await this.page.waitForTimeout(1000);
  }

  /**
   * Toggle the enabled switch using Semantics label
   */
  async toggleEnabled(): Promise<void> {
    await this.protectionEnabledSwitch.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set IP burst limit by finding and filling the input field
   * Label in Flutter: "Per-IP Burst Limit"
   */
  async setIpBurstLimit(value: number): Promise<void> {
    // Find the input using the exact label text from Flutter SettingsField
    const input = this.page.getByLabel('Per-IP Burst Limit').or(
      this.page.locator('input').filter({ hasText: /burst/i })
    ).first();
    await input.click();
    await input.fill('');
    await input.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set IP sustained limit
   * Label in Flutter: "Per-IP Sustained Limit"
   */
  async setIpSustainedLimit(value: number): Promise<void> {
    const input = this.page.getByLabel('Per-IP Sustained Limit').or(
      this.page.getByLabel(/sustained/i)
    ).first();
    await input.click();
    await input.fill('');
    await input.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set tenant limit
   * Label in Flutter: "Tenant Limit"
   */
  async setTenantLimit(value: number): Promise<void> {
    const input = this.page.getByLabel('Tenant Limit').or(
      this.page.getByLabel(/tenant.*limit/i)
    ).first();
    await input.click();
    await input.fill('');
    await input.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle adaptive thresholds using Semantics label
   */
  async toggleAdaptive(): Promise<void> {
    await this.adaptiveSwitch.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle slowloris detection using Semantics label
   */
  async toggleSlowloris(): Promise<void> {
    await this.slowlorisSwitch.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle DDoS detection using Semantics label
   */
  async toggleDdosDetection(): Promise<void> {
    await this.ddosDetectionSwitch.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block threshold
   * Label in Flutter: "Auto-Block Threshold"
   */
  async setAutoBlockThreshold(value: number): Promise<void> {
    const input = this.page.getByLabel('Auto-Block Threshold').or(
      this.page.getByLabel(/auto.*block.*threshold/i)
    ).first();
    await input.click();
    await input.fill('');
    await input.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block duration in seconds
   * Label in Flutter: "Auto-Block Duration"
   */
  async setAutoBlockDuration(seconds: number): Promise<void> {
    const input = this.page.getByLabel('Auto-Block Duration').or(
      this.page.getByLabel(/auto.*block.*duration/i)
    ).first();
    await input.click();
    await input.fill('');
    await input.fill(seconds.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Save configuration - NOTE: The app auto-saves, so this is a no-op
   * Kept for backwards compatibility with tests
   */
  async saveConfig(): Promise<void> {
    // The DoS protection screen auto-saves changes
    // Just wait a moment to ensure auto-save completes
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    // Wait for loading to complete
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    // Wait for either the title or configuration section
    await this.page.waitForSelector('text=/DoS Protection|Configuration|Threat Level/', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
    // Small delay for content to render
    await this.page.waitForTimeout(500);
  }

  /**
   * Assert DoS page is displayed
   */
  async assertDosDisplayed(): Promise<void> {
    // Check for the page title or any key element
    const hasTitle = await this.pageTitle.isVisible().catch(() => false);
    const hasThreat = await this.threatLevel.isVisible().catch(() => false);
    const hasConfig = await this.page.getByText('Configuration').isVisible().catch(() => false);

    expect(hasTitle || hasThreat || hasConfig).toBeTruthy();
  }

  /**
   * Get blocked IPs count value
   */
  async getBlockedIpsCount(): Promise<number> {
    try {
      // Look for a number near "Blocked IPs" text
      const statsSection = this.page.locator('text=/Blocked IPs/');
      const parent = statsSection.locator('..');
      const text = await parent.textContent();
      const match = text?.match(/(\d+)/);
      return match ? parseInt(match[1], 10) : 0;
    } catch {
      return 0;
    }
  }

  /**
   * Get threat level text
   */
  async getThreatLevel(): Promise<string> {
    const levels = ['CRITICAL', 'HIGH', 'MEDIUM', 'LOW', 'NORMAL'];
    for (const level of levels) {
      const found = await this.page.getByText(level, { exact: true }).isVisible().catch(() => false);
      if (found) {
        return level.toLowerCase();
      }
    }
    return 'unknown';
  }

  /**
   * Get attack history panel
   */
  get attackHistory(): Locator {
    return this.page.getByText(/attack.*history|recent.*attacks/i).first();
  }

  /**
   * Wait for success message (for operations that show feedback)
   */
  async waitForSuccess(): Promise<void> {
    await this.page.getByText(/success|saved|updated/i).waitFor({
      state: 'visible',
      timeout: 5000
    }).catch(() => {});
    await this.page.waitForTimeout(300);
  }

  /**
   * Reset rate limit counters
   */
  async resetCounters(): Promise<void> {
    await this.page.getByText(/reset.*counters/i).click();
    // Confirm if dialog appears
    await this.page.getByRole('button', { name: /confirm|reset/i }).click().catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Block an IP address
   */
  async blockIp(ip: string): Promise<void> {
    // Find and click add button in blocked IPs section
    await this.page.getByRole('button', { name: /add|block/i }).first().click();

    // Fill IP in dialog
    await this.page.getByRole('textbox').first().fill(ip);

    // Submit
    await this.page.getByRole('button', { name: /block|add|confirm/i }).last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Unblock an IP address
   */
  async unblockIp(ip: string): Promise<void> {
    // Find the IP in the list and click delete
    const ipRow = this.page.getByText(ip);
    await ipRow.locator('..').getByRole('button').first().click();
    await this.page.waitForTimeout(500);
  }
}
