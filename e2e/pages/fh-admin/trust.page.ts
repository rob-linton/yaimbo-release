import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Trust System screen.
 *
 * NOTE: The Trust System screen auto-saves configuration changes.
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
    return this.page.getByText('Trust System', { exact: false }).first();
  }

  // Enabled toggle
  get enabledToggle(): Locator {
    return this.page.getByRole('switch').first();
  }

  // Trust level adjustment inputs - these are labeled inputs
  get level0AdjustmentInput(): Locator {
    return this.page.getByLabel(/unknown|level.*0/i).first();
  }

  get level1AdjustmentInput(): Locator {
    return this.page.getByLabel(/establishing|level.*1/i).first();
  }

  get level2AdjustmentInput(): Locator {
    return this.page.getByLabel(/trusted|level.*2/i).first();
  }

  get level3AdjustmentInput(): Locator {
    return this.page.getByLabel(/suspect|level.*3/i).first();
  }

  // Promote threshold
  get promoteThresholdInput(): Locator {
    return this.page.getByLabel(/promote.*threshold/i).first();
  }

  // Recovery cooldown
  get recoveryCooldownInput(): Locator {
    return this.page.getByLabel(/recovery.*cooldown/i).first();
  }

  // Feature toggles
  get behavioralToggle(): Locator {
    return this.page.getByRole('switch').nth(1);
  }

  get crossSystemToggle(): Locator {
    return this.page.getByRole('switch').nth(2);
  }

  // Stats panel
  get statsPanel(): Locator {
    return this.page.getByText(/statistics|stats/i).first();
  }

  // Cache stats panel
  get cacheStats(): Locator {
    return this.page.getByText(/cache/i).first();
  }

  // Level distribution panel
  get levelDistribution(): Locator {
    return this.page.getByText(/distribution|trust.*levels/i).first();
  }

  // Recent events panel
  get eventsPanel(): Locator {
    return this.page.getByText(/recent.*events|trust.*events/i).first();
  }

  get recentEvents(): Locator {
    return this.eventsPanel;
  }

  // IP lookup
  get ipLookupInput(): Locator {
    return this.page.getByLabel(/ip.*lookup|look.*up.*ip/i).first();
  }

  get ipLookupButton(): Locator {
    return this.page.getByRole('button', { name: /lookup|search/i });
  }

  // IP profile card (appears after lookup)
  get ipProfileCard(): Locator {
    return this.page.getByText(/trust.*profile|ip.*profile/i).first();
  }

  get lookupResults(): Locator {
    return this.ipProfileCard;
  }

  // Reset IP button (in profile card)
  get resetIpButton(): Locator {
    return this.page.getByRole('button', { name: /reset/i });
  }

  // Set level button (in profile card)
  get setLevelButton(): Locator {
    return this.page.getByRole('button', { name: /set.*level|change.*level/i });
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('role=progressbar');
  }

  // Actions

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
    const input = inputs[level];
    await input.click();
    await input.clear();
    await input.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set promote threshold
   */
  async setPromoteThreshold(value: number): Promise<void> {
    await this.promoteThresholdInput.click();
    await this.promoteThresholdInput.clear();
    await this.promoteThresholdInput.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set recovery cooldown
   */
  async setRecoveryCooldown(seconds: number): Promise<void> {
    await this.recoveryCooldownInput.click();
    await this.recoveryCooldownInput.clear();
    await this.recoveryCooldownInput.fill(seconds.toString());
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
    await this.ipLookupInput.click();
    await this.ipLookupInput.clear();
    await this.ipLookupInput.fill(ip);
    await this.ipLookupButton.click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Reset an IP to Unknown level
   */
  async resetIp(ip: string): Promise<void> {
    await this.lookupIp(ip);
    await this.resetIpButton.click();
    // Confirm if dialog appears
    await this.page.getByRole('button', { name: /confirm|reset/i }).click().catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Reset IP trust profile (super-admin only) - alias for resetIp
   */
  async resetIpProfile(ip: string): Promise<void> {
    await this.resetIp(ip);
  }

  /**
   * Set an IP to a specific trust level
   */
  async setIpLevel(ip: string, level: number): Promise<void> {
    await this.lookupIp(ip);
    await this.setLevelButton.click();
    // Select level from dialog
    await this.page.getByText(`Level ${level}`, { exact: false }).or(
      this.page.getByText(`${level}`, { exact: true })
    ).click();
    // Confirm
    await this.page.getByRole('button', { name: /confirm|set/i }).click().catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Set IP trust level (super-admin only) - alias for setIpLevel
   */
  async setIpTrustLevel(ip: string, level: number): Promise<void> {
    await this.setIpLevel(ip, level);
  }

  /**
   * Save configuration - NOTE: auto-saves, kept for backwards compatibility
   */
  async save(): Promise<void> {
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=/Trust System|Trust|Configuration/', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Assert Trust page is displayed
   */
  async assertTrustDisplayed(): Promise<void> {
    const hasTitle = await this.pageTitle.isVisible().catch(() => false);
    const hasConfig = await this.page.getByText('Configuration').isVisible().catch(() => false);
    const hasTrust = await this.page.getByText('Trust').first().isVisible().catch(() => false);

    expect(hasTitle || hasConfig || hasTrust).toBeTruthy();
  }

  /**
   * Get IP trust level from profile card
   */
  async getIpTrustLevel(): Promise<string> {
    const levels = ['Unknown', 'Establishing', 'Trusted', 'Suspect', 'Malicious'];
    for (const level of levels) {
      const found = await this.page.getByText(level, { exact: true }).isVisible().catch(() => false);
      if (found) {
        return level.toLowerCase();
      }
    }
    return 'unknown';
  }

  /**
   * Get proactive toggle
   */
  get proactiveToggle(): Locator {
    return this.page.getByRole('switch').nth(3);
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
    return this.page.getByLabel(/frequency/i).first();
  }

  /**
   * Set proactive frequency
   */
  async setProactiveFrequency(frequency: 'hourly' | 'daily' | 'weekly'): Promise<void> {
    await this.proactiveFrequency.click();
    await this.page.getByText(frequency, { exact: false }).click();
    await this.page.waitForTimeout(500);
  }
}
