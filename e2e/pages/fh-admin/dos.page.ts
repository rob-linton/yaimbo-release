import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the DoS Protection screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class DosPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/dos');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=DoS Protection').first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Enabled toggle
  get enabledToggle(): Locator {
    return this.page.locator('text=Protection Enabled').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  // Mode selector buttons
  get modeOff(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-off"]').or(
      this.page.locator('text=Off').first()
    );
  }

  get modeWarn(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-warn"]').or(
      this.page.locator('text=Warn').first()
    );
  }

  get modeThrottle(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-throttle"]').or(
      this.page.locator('text=Throttle').first()
    );
  }

  get modeBlock(): Locator {
    return this.page.locator('[flt-semantics-identifier="dos-mode-block"]').or(
      this.page.locator('text=Block').first()
    );
  }

  // Rate limit inputs
  get ipBurstLimitInput(): Locator {
    return this.page.locator('text=Per-IP Burst Limit').locator('..').locator('input');
  }

  get ipSustainedLimitInput(): Locator {
    return this.page.locator('text=Per-IP Sustained Limit').locator('..').locator('input');
  }

  get tenantLimitInput(): Locator {
    return this.page.locator('text=Tenant Limit').locator('..').locator('input');
  }

  // Advanced detection toggles
  get adaptiveToggle(): Locator {
    return this.page.locator('text=Adaptive Thresholds').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get slowlorisToggle(): Locator {
    return this.page.locator('text=Slowloris Detection').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get ddosDetectionToggle(): Locator {
    return this.page.locator('text=DDoS Detection').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  // Auto-block settings
  get autoBlockThresholdInput(): Locator {
    return this.page.locator('text=Auto-Block Threshold').locator('..').locator('input');
  }

  get autoBlockDurationInput(): Locator {
    return this.page.locator('text=Auto-Block Duration').locator('..').locator('input');
  }

  // Threat level card
  get threatLevelCard(): Locator {
    return this.page.locator('text=Threat Level').first().locator('..');
  }

  // Stats cards
  get blockedIpsCount(): Locator {
    return this.page.locator('text=Blocked IPs').locator('..');
  }

  get totalBlockedCount(): Locator {
    return this.page.locator('text=Total Blocked').locator('..');
  }

  get totalThrottledCount(): Locator {
    return this.page.locator('text=Total Throttled').locator('..');
  }

  // Blocked IPs panel
  get blockedIpsPanel(): Locator {
    return this.page.locator('text=Blocked IPs').first().locator('..');
  }

  // Top offenders panel
  get topOffendersPanel(): Locator {
    return this.page.locator('text=Top Offenders').first().locator('..');
  }

  // Actions panel
  get resetCountersButton(): Locator {
    return this.page.locator('text=Reset Rate Limit Counters');
  }

  get addBlockButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="add-block-button"]').or(
      this.blockedIpsPanel.locator('button').filter({ hasText: /add|plus|\+/i })
    );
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
   * Toggle DoS protection enabled state
   */
  async toggleEnabled(): Promise<void> {
    await this.enabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set DoS mode
   */
  async setMode(mode: 'off' | 'warn' | 'throttle' | 'block'): Promise<void> {
    switch (mode) {
      case 'off':
        await this.modeOff.click();
        break;
      case 'warn':
        await this.modeWarn.click();
        break;
      case 'throttle':
        await this.modeThrottle.click();
        break;
      case 'block':
        await this.modeBlock.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Set IP burst limit
   */
  async setIpBurstLimit(value: number): Promise<void> {
    await flutterFill(this.page, this.ipBurstLimitInput, value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set IP sustained limit
   */
  async setIpSustainedLimit(value: number): Promise<void> {
    await flutterFill(this.page, this.ipSustainedLimitInput, value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set tenant limit
   */
  async setTenantLimit(value: number): Promise<void> {
    await flutterFill(this.page, this.tenantLimitInput, value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle adaptive thresholds
   */
  async toggleAdaptive(): Promise<void> {
    await this.adaptiveToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle slowloris detection
   */
  async toggleSlowloris(): Promise<void> {
    await this.slowlorisToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle DDoS detection
   */
  async toggleDdosDetection(): Promise<void> {
    await this.ddosDetectionToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Block an IP address manually
   */
  async blockIp(ip: string, reason: string = 'Manual block', durationHours: number = 24): Promise<void> {
    await this.addBlockButton.click();

    // Fill the dialog
    await this.page.locator('input').filter({ hasText: '' }).first().fill(ip);
    const reasonInput = this.page.locator('text=Reason').locator('..').locator('input');
    if (await reasonInput.isVisible()) {
      await flutterFill(this.page, reasonInput, reason);
    }

    // Submit
    await this.page.locator('text=Block').last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Unblock an IP address
   */
  async unblockIp(ip: string): Promise<void> {
    const ipRow = this.page.locator(`text=${ip}`).locator('..').locator('..');
    await ipRow.locator('button').filter({ has: this.page.locator('[data-icon="close"], text=×') }).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Reset rate limit counters
   */
  async resetCounters(): Promise<void> {
    await this.resetCountersButton.click();
    // Confirm dialog
    await this.page.locator('text=Reset Counters').last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=DoS Protection, text=Threat Level, text=Configuration', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
  }

  /**
   * Assert DoS page is displayed
   */
  async assertDosDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get threat level text
   */
  async getThreatLevel(): Promise<string> {
    const levels = ['CRITICAL', 'HIGH', 'MEDIUM', 'LOW', 'NORMAL'];
    for (const level of levels) {
      const indicator = this.page.locator(`text=${level}`).first();
      if (await indicator.isVisible().catch(() => false)) {
        return level.toLowerCase();
      }
    }
    return 'unknown';
  }

  /**
   * Get blocked IPs count
   */
  async getBlockedIpsCountValue(): Promise<number> {
    const text = await this.blockedIpsCount.textContent();
    const match = text?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Alias for getBlockedIpsCountValue (used by tests)
   */
  async getBlockedIpsCount(): Promise<number> {
    return this.getBlockedIpsCountValue();
  }

  /**
   * Save configuration changes
   */
  async saveConfig(): Promise<void> {
    const saveButton = this.page.locator('text=Save').or(this.page.locator('text=Apply'));
    await saveButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block threshold
   */
  async setAutoBlockThreshold(value: number): Promise<void> {
    await flutterFill(this.page, this.autoBlockThresholdInput, value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block duration in seconds
   */
  async setAutoBlockDuration(seconds: number): Promise<void> {
    await flutterFill(this.page, this.autoBlockDurationInput, seconds.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Get threat level indicator
   */
  get threatLevel(): Locator {
    return this.threatLevelCard;
  }

  /**
   * Get attack history panel
   */
  get attackHistory(): Locator {
    return this.page.locator('text=Attack History').or(this.page.locator('text=Recent Attacks')).first().locator('..');
  }

  /**
   * Wait for success message
   */
  async waitForSuccess(): Promise<void> {
    await this.page.locator('text=Success').or(
      this.page.locator('text=Saved').or(
        this.page.locator('text=Updated')
      )
    ).waitFor({ state: 'visible', timeout: 5000 }).catch(() => {});
    await this.page.waitForTimeout(500);
  }
}
