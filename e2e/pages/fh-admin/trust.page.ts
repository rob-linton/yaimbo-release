import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Trust System screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class TrustPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/trust');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Trust System').first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Enabled toggle
  get enabledToggle(): Locator {
    return this.page.locator('text=Trust System Enabled').or(this.page.locator('text=Enabled'))
      .locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  // Trust level adjustments
  get level0AdjustmentInput(): Locator {
    return this.page.locator('text=Unknown').or(this.page.locator('text=Level 0'))
      .locator('..').locator('input');
  }

  get level1AdjustmentInput(): Locator {
    return this.page.locator('text=Establishing').or(this.page.locator('text=Level 1'))
      .locator('..').locator('input');
  }

  get level2AdjustmentInput(): Locator {
    return this.page.locator('text=Trusted').or(this.page.locator('text=Level 2'))
      .locator('..').locator('input');
  }

  get level3AdjustmentInput(): Locator {
    return this.page.locator('text=Suspect').or(this.page.locator('text=Level 3'))
      .locator('..').locator('input');
  }

  // Promote threshold
  get promoteThresholdInput(): Locator {
    return this.page.locator('text=Promote Threshold').locator('..').locator('input');
  }

  // Recovery cooldown
  get recoveryCooldownInput(): Locator {
    return this.page.locator('text=Recovery Cooldown').locator('..').locator('input');
  }

  // Feature toggles
  get behavioralToggle(): Locator {
    return this.page.locator('text=Behavioral').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get crossSystemToggle(): Locator {
    return this.page.locator('text=Cross-System').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  // Stats panel
  get statsPanel(): Locator {
    return this.page.locator('text=Statistics').or(this.page.locator('text=Stats')).first().locator('..');
  }

  // Recent events panel
  get eventsPanel(): Locator {
    return this.page.locator('text=Recent Events').or(this.page.locator('text=Trust Events')).first().locator('..');
  }

  // IP lookup
  get ipLookupInput(): Locator {
    return this.page.locator('text=IP Lookup').or(this.page.locator('text=Look up IP'))
      .locator('..').locator('input');
  }

  get ipLookupButton(): Locator {
    return this.page.locator('text=Lookup').or(this.page.locator('text=Search'));
  }

  // IP profile card (appears after lookup)
  get ipProfileCard(): Locator {
    return this.page.locator('text=Trust Profile').or(this.page.locator('text=IP Profile')).locator('..');
  }

  // Reset IP button (in profile card)
  get resetIpButton(): Locator {
    return this.page.locator('text=Reset').or(this.page.locator('text=Reset to Unknown'));
  }

  // Set level buttons (in profile card)
  get setLevelButton(): Locator {
    return this.page.locator('text=Set Level').or(this.page.locator('text=Change Level'));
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
   * Toggle trust system enabled state
   */
  async toggleEnabled(): Promise<void> {
    await this.enabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set trust level adjustment
   */
  async setLevelAdjustment(level: 0 | 1 | 2 | 3, value: number): Promise<void> {
    const inputs = [this.level0AdjustmentInput, this.level1AdjustmentInput, this.level2AdjustmentInput, this.level3AdjustmentInput];
    await flutterFill(this.page, inputs[level], value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set promote threshold
   */
  async setPromoteThreshold(value: number): Promise<void> {
    await flutterFill(this.page, this.promoteThresholdInput, value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set recovery cooldown
   */
  async setRecoveryCooldown(seconds: number): Promise<void> {
    await flutterFill(this.page, this.recoveryCooldownInput, seconds.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle behavioral analysis
   */
  async toggleBehavioral(): Promise<void> {
    await this.behavioralToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle cross-system integration
   */
  async toggleCrossSystem(): Promise<void> {
    await this.crossSystemToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Look up an IP address
   */
  async lookupIp(ip: string): Promise<void> {
    await flutterFill(this.page, this.ipLookupInput, ip);
    await this.ipLookupButton.click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Reset an IP to Unknown level
   */
  async resetIp(ip: string): Promise<void> {
    // First look up the IP
    await this.lookupIp(ip);
    // Then reset
    await this.resetIpButton.click();
    // Confirm if dialog appears
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Reset'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Set an IP to a specific trust level
   */
  async setIpLevel(ip: string, level: number): Promise<void> {
    // First look up the IP
    await this.lookupIp(ip);
    // Then set level
    await this.setLevelButton.click();
    // Select level from dialog
    await this.page.locator(`text=Level ${level}`).or(this.page.locator(`text=${level}`)).click();
    // Confirm
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Set'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=Trust System, text=Trust, text=Configuration', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
  }

  /**
   * Assert Trust page is displayed
   */
  async assertTrustDisplayed(): Promise<void> {
    const hasContent = await this.page.locator('text=Trust').first().isVisible();
    expect(hasContent).toBeTruthy();
  }

  /**
   * Get IP trust level from profile card
   */
  async getIpTrustLevel(): Promise<string> {
    const levels = ['Unknown', 'Establishing', 'Trusted', 'Suspect', 'Malicious'];
    for (const level of levels) {
      const indicator = this.ipProfileCard.locator(`text=${level}`);
      if (await indicator.isVisible().catch(() => false)) {
        return level.toLowerCase();
      }
    }
    return 'unknown';
  }

  /**
   * Save configuration changes
   */
  async save(): Promise<void> {
    const saveButton = this.page.locator('text=Save').or(this.page.locator('text=Apply'));
    await saveButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Get cache stats panel
   */
  get cacheStats(): Locator {
    return this.page.locator('text=Cache').or(this.page.locator('text=Cache Stats')).first().locator('..');
  }

  /**
   * Get level distribution panel
   */
  get levelDistribution(): Locator {
    return this.page.locator('text=Distribution').or(this.page.locator('text=Trust Levels')).first().locator('..');
  }

  /**
   * Get lookup results panel
   */
  get lookupResults(): Locator {
    return this.ipProfileCard;
  }

  /**
   * Reset IP trust profile (super-admin only)
   */
  async resetIpProfile(ip: string): Promise<void> {
    await this.resetIp(ip);
  }

  /**
   * Set IP trust level (super-admin only)
   */
  async setIpTrustLevel(ip: string, level: number): Promise<void> {
    await this.setIpLevel(ip, level);
  }

  /**
   * Get recent events panel
   */
  get recentEvents(): Locator {
    return this.eventsPanel;
  }

  /**
   * Get proactive toggle
   */
  get proactiveToggle(): Locator {
    return this.page.locator('text=Proactive').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  /**
   * Toggle proactive monitoring
   */
  async toggleProactive(): Promise<void> {
    await this.proactiveToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Get proactive frequency selector
   */
  get proactiveFrequency(): Locator {
    return this.page.locator('text=Frequency').locator('..').locator('select, [role="combobox"]');
  }

  /**
   * Set proactive frequency
   */
  async setProactiveFrequency(frequency: 'hourly' | 'daily' | 'weekly'): Promise<void> {
    await this.proactiveFrequency.click();
    await this.page.locator(`text=${frequency}`).click();
    await this.page.waitForTimeout(500);
  }
}
