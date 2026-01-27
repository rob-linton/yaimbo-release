import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Bot Protection screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class BotProtectionPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/bot-protection');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Bot Protection').first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Stats panel
  get totalBlocksStat(): Locator {
    return this.page.locator('text=Total Blocks').locator('..');
  }

  get enabledCategoriesStat(): Locator {
    return this.page.locator('text=Enabled Categories').or(this.page.locator('text=Categories'));
  }

  // Categories panel
  get categoriesPanel(): Locator {
    return this.page.locator('text=Categories').first().locator('..');
  }

  // Recent blocks panel
  get recentBlocksPanel(): Locator {
    return this.page.locator('text=Recent Blocks').first().locator('..');
  }

  // Whitelist panel
  get whitelistPanel(): Locator {
    return this.page.locator('text=Whitelist').first().locator('..');
  }

  // Auto-block panel
  get autoBlockPanel(): Locator {
    return this.page.locator('text=Auto-Block').first().locator('..');
  }

  // Auto-block mode selector
  get autoBlockModeOff(): Locator {
    return this.autoBlockPanel.locator('text=Off');
  }

  get autoBlockModeWarn(): Locator {
    return this.autoBlockPanel.locator('text=Warn');
  }

  get autoBlockModeBlock(): Locator {
    return this.autoBlockPanel.locator('text=Block');
  }

  // Auto-block threshold input
  get autoBlockThresholdInput(): Locator {
    return this.page.locator('text=Threshold').locator('..').locator('input');
  }

  // Auto-block duration input
  get autoBlockDurationInput(): Locator {
    return this.page.locator('text=Duration').locator('..').locator('input');
  }

  // Add whitelist entry button
  get addWhitelistButton(): Locator {
    return this.whitelistPanel.locator('button').filter({ hasText: /add|plus|\+/i });
  }

  // Reset counts button
  get resetCountsButton(): Locator {
    return this.page.locator('text=Reset Counts').or(this.page.locator('text=Reset Block Counts'));
  }

  // Refresh button
  get refreshButton(): Locator {
    return this.page.locator('button').filter({ has: this.page.locator('[data-icon="refresh"]') });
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
   * Toggle a bot category
   */
  async toggleCategory(categoryName: string): Promise<void> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first().locator('..');
    const toggle = categoryRow.locator('[role="switch"], input[type="checkbox"]').first();
    await toggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Enable a bot category
   */
  async enableCategory(categoryName: string): Promise<void> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first().locator('..');
    const toggle = categoryRow.locator('[role="switch"], input[type="checkbox"]').first();
    const isChecked = await toggle.isChecked().catch(() => false);
    if (!isChecked) {
      await toggle.click();
      await this.page.waitForTimeout(500);
    }
  }

  /**
   * Disable a bot category
   */
  async disableCategory(categoryName: string): Promise<void> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first().locator('..');
    const toggle = categoryRow.locator('[role="switch"], input[type="checkbox"]').first();
    const isChecked = await toggle.isChecked().catch(() => false);
    if (isChecked) {
      await toggle.click();
      await this.page.waitForTimeout(500);
    }
  }

  /**
   * Set auto-block mode
   */
  async setAutoBlockMode(mode: 'off' | 'warn' | 'block'): Promise<void> {
    switch (mode) {
      case 'off':
        await this.autoBlockModeOff.click();
        break;
      case 'warn':
        await this.autoBlockModeWarn.click();
        break;
      case 'block':
        await this.autoBlockModeBlock.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Add a path to whitelist
   */
  async addPathWhitelist(path: string): Promise<void> {
    await this.addWhitelistButton.click();

    // Fill dialog - select path type and enter value
    const pathOption = this.page.locator('text=Path').first();
    if (await pathOption.isVisible()) {
      await pathOption.click();
    }

    const input = this.page.locator('input').last();
    await input.fill(path);

    // Submit
    await this.page.locator('text=Add').last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Add a user agent to whitelist
   */
  async addUaWhitelist(userAgent: string): Promise<void> {
    await this.addWhitelistButton.click();

    // Fill dialog - select UA type and enter value
    const uaOption = this.page.locator('text=User Agent').or(this.page.locator('text=UA'));
    if (await uaOption.isVisible()) {
      await uaOption.click();
    }

    const input = this.page.locator('input').last();
    await input.fill(userAgent);

    // Submit
    await this.page.locator('text=Add').last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Remove a whitelist entry
   */
  async removeWhitelistEntry(entry: string): Promise<void> {
    const entryRow = this.page.locator(`text=${entry}`).locator('..').locator('..');
    await entryRow.locator('button').filter({ has: this.page.locator('[data-icon="close"], text=×, [data-icon="delete"]') }).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Reset bot block counts
   */
  async resetCounts(): Promise<void> {
    await this.resetCountsButton.click();
    // Confirm dialog if present
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Reset'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * View category details
   */
  async viewCategoryDetails(categoryName: string): Promise<void> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first();
    await categoryRow.click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=Bot Protection, text=Categories, text=Whitelist', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
  }

  /**
   * Assert Bot Protection page is displayed
   */
  async assertBotProtectionDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get total blocks count
   */
  async getTotalBlocksCount(): Promise<number> {
    const text = await this.totalBlocksStat.textContent();
    const match = text?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Check if a category is enabled
   */
  async isCategoryEnabled(categoryName: string): Promise<boolean> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first().locator('..');
    const toggle = categoryRow.locator('[role="switch"], input[type="checkbox"]').first();
    return toggle.isChecked().catch(() => false);
  }

  /**
   * Get category list panel
   */
  get categoryList(): Locator {
    return this.categoriesPanel;
  }

  /**
   * Get whitelist entries list
   */
  get whitelistEntries(): Locator {
    return this.whitelistPanel;
  }

  /**
   * Set auto-block threshold
   */
  async setAutoBlockThreshold(value: number): Promise<void> {
    await this.autoBlockThresholdInput.clear();
    await this.autoBlockThresholdInput.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block duration in hours
   */
  async setAutoBlockDuration(hours: number): Promise<void> {
    await this.autoBlockDurationInput.clear();
    await this.autoBlockDurationInput.fill(hours.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set reset mode (daily or rolling)
   */
  async setResetMode(mode: 'daily' | 'rolling'): Promise<void> {
    const modeSelector = this.page.locator('text=Reset Mode').locator('..').locator('select, [role="combobox"]');
    if (await modeSelector.isVisible()) {
      await modeSelector.click();
      await this.page.locator(`text=${mode}`).click();
    } else {
      const modeButton = this.page.locator(`text=${mode.charAt(0).toUpperCase() + mode.slice(1)}`);
      await modeButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Get total blocked count (alias for getTotalBlocksCount)
   */
  async getTotalBlockedCount(): Promise<number> {
    return this.getTotalBlocksCount();
  }

  /**
   * Get recent blocks list panel
   */
  get recentBlocksList(): Locator {
    return this.recentBlocksPanel;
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

  /**
   * Get a category item locator by name
   */
  getCategoryItem(categoryName: string): Locator {
    return this.page.locator(`text=${categoryName}`).first().locator('..');
  }

  /**
   * Get category details panel (after clicking on a category)
   */
  get categoryDetails(): Locator {
    return this.page.locator('text=Category Details').or(this.page.locator('text=Patterns')).first().locator('..');
  }
}
