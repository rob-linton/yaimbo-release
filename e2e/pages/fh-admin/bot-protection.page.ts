import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Bot Protection screen.
 *
 * NOTE: The Bot Protection screen auto-saves changes when toggling categories.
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
    return this.page.getByText('Bot Protection', { exact: false }).first();
  }

  // Stats panel
  get totalBlocksStat(): Locator {
    return this.page.getByText('Total Blocks').first();
  }

  get enabledCategoriesStat(): Locator {
    return this.page.getByText(/enabled.*categories|categories/i).first();
  }

  // Categories panel
  get categoriesPanel(): Locator {
    return this.page.getByText('Categories').first();
  }

  // Category list - returns the container with categories
  get categoryList(): Locator {
    return this.page.locator('[class*="category"]').or(
      this.page.getByText('Categories').locator('..')
    );
  }

  // Recent blocks panel
  get recentBlocksPanel(): Locator {
    return this.page.getByText('Recent Blocks').first();
  }

  get recentBlocksList(): Locator {
    return this.recentBlocksPanel;
  }

  // Whitelist panel
  get whitelistPanel(): Locator {
    return this.page.getByText('Whitelist').first();
  }

  get whitelistEntries(): Locator {
    return this.whitelistPanel;
  }

  // Auto-block panel
  get autoBlockPanel(): Locator {
    return this.page.getByText('Auto-Block').first();
  }

  // Auto-block mode selectors
  get autoBlockModeOff(): Locator {
    return this.page.getByRole('button', { name: /off/i }).or(
      this.page.getByText('OFF', { exact: true })
    );
  }

  get autoBlockModeWarn(): Locator {
    return this.page.getByRole('button', { name: /warn/i }).or(
      this.page.getByText('WARN', { exact: true })
    );
  }

  get autoBlockModeBlock(): Locator {
    return this.page.getByRole('button', { name: /block/i }).or(
      this.page.getByText('BLOCK', { exact: true })
    );
  }

  // Auto-block threshold input
  get autoBlockThresholdInput(): Locator {
    return this.page.getByLabel(/threshold/i).first();
  }

  // Auto-block duration input
  get autoBlockDurationInput(): Locator {
    return this.page.getByLabel(/duration/i).first();
  }

  // Add whitelist entry button
  get addWhitelistButton(): Locator {
    return this.page.getByRole('button', { name: /add/i }).first();
  }

  // Reset counts button
  get resetCountsButton(): Locator {
    return this.page.getByText(/reset.*counts|reset.*block/i).first();
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('role=progressbar');
  }

  // Actions

  /**
   * Toggle a bot category by name
   */
  async toggleCategory(categoryName: string): Promise<void> {
    // Find the category text and click the nearby switch
    const categoryText = this.page.getByText(categoryName, { exact: false }).first();
    const parentRow = categoryText.locator('..');
    const toggle = parentRow.getByRole('switch').or(parentRow.locator('input[type="checkbox"]'));

    if (await toggle.isVisible({ timeout: 3000 }).catch(() => false)) {
      await toggle.click();
    } else {
      // Try clicking the category row itself
      await categoryText.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Enable a bot category
   */
  async enableCategory(categoryName: string): Promise<void> {
    const categoryText = this.page.getByText(categoryName, { exact: false }).first();
    const parentRow = categoryText.locator('..');
    const toggle = parentRow.getByRole('switch').first();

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
    const categoryText = this.page.getByText(categoryName, { exact: false }).first();
    const parentRow = categoryText.locator('..');
    const toggle = parentRow.getByRole('switch').first();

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
    let button: Locator;
    switch (mode) {
      case 'off':
        button = this.autoBlockModeOff;
        break;
      case 'warn':
        button = this.autoBlockModeWarn;
        break;
      case 'block':
        button = this.autoBlockModeBlock;
        break;
    }
    await button.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Add a path to whitelist
   */
  async addPathWhitelist(path: string): Promise<void> {
    await this.addWhitelistButton.click();

    // Select path type if option available
    await this.page.getByText('Path', { exact: true }).click().catch(() => {});

    // Fill path value
    await this.page.getByRole('textbox').last().fill(path);

    // Submit
    await this.page.getByRole('button', { name: /add|save|confirm/i }).last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Add a user agent to whitelist
   */
  async addUaWhitelist(userAgent: string): Promise<void> {
    await this.addWhitelistButton.click();

    // Select UA type
    await this.page.getByText(/user.*agent|ua/i).click().catch(() => {});

    // Fill UA value
    await this.page.getByRole('textbox').last().fill(userAgent);

    // Submit
    await this.page.getByRole('button', { name: /add|save|confirm/i }).last().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Remove a whitelist entry
   */
  async removeWhitelistEntry(entry: string): Promise<void> {
    const entryText = this.page.getByText(entry);
    const parentRow = entryText.locator('..');
    await parentRow.getByRole('button').first().click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Reset bot block counts
   */
  async resetCounts(): Promise<void> {
    await this.resetCountsButton.click();
    // Confirm dialog if present
    await this.page.getByRole('button', { name: /confirm|reset/i }).click().catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * View category details
   */
  async viewCategoryDetails(categoryName: string): Promise<void> {
    await this.page.getByText(categoryName).first().click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    await this.page.waitForSelector('text=/Bot Protection|Categories|Whitelist/', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Assert Bot Protection page is displayed
   */
  async assertBotProtectionDisplayed(): Promise<void> {
    const hasTitle = await this.pageTitle.isVisible().catch(() => false);
    const hasCategories = await this.categoriesPanel.isVisible().catch(() => false);

    expect(hasTitle || hasCategories).toBeTruthy();
  }

  /**
   * Get total blocks count
   */
  async getTotalBlocksCount(): Promise<number> {
    try {
      const text = await this.totalBlocksStat.locator('..').textContent();
      const match = text?.match(/(\d+)/);
      return match ? parseInt(match[1], 10) : 0;
    } catch {
      return 0;
    }
  }

  /**
   * Check if a category is enabled
   */
  async isCategoryEnabled(categoryName: string): Promise<boolean> {
    const categoryText = this.page.getByText(categoryName, { exact: false }).first();
    const parentRow = categoryText.locator('..');
    const toggle = parentRow.getByRole('switch').first();
    return toggle.isChecked().catch(() => false);
  }

  /**
   * Set auto-block threshold
   */
  async setAutoBlockThreshold(value: number): Promise<void> {
    await this.autoBlockThresholdInput.click();
    await this.autoBlockThresholdInput.clear();
    await this.autoBlockThresholdInput.fill(value.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set auto-block duration in hours
   */
  async setAutoBlockDuration(hours: number): Promise<void> {
    await this.autoBlockDurationInput.click();
    await this.autoBlockDurationInput.clear();
    await this.autoBlockDurationInput.fill(hours.toString());
    await this.page.keyboard.press('Enter');
    await this.page.waitForTimeout(500);
  }

  /**
   * Set reset mode (daily or rolling)
   */
  async setResetMode(mode: 'daily' | 'rolling'): Promise<void> {
    // Find the reset mode selector
    const modeText = mode.charAt(0).toUpperCase() + mode.slice(1);
    await this.page.getByRole('button', { name: new RegExp(modeText, 'i') }).click().catch(async () => {
      // Try dropdown approach
      await this.page.getByText(/reset.*mode/i).locator('..').getByRole('combobox').click();
      await this.page.getByText(modeText).click();
    });
    await this.page.waitForTimeout(500);
  }

  /**
   * Get total blocked count (alias)
   */
  async getTotalBlockedCount(): Promise<number> {
    return this.getTotalBlocksCount();
  }

  /**
   * Wait for success message
   */
  async waitForSuccess(): Promise<void> {
    await this.page.getByText(/success|saved|updated/i).waitFor({
      state: 'visible',
      timeout: 5000
    }).catch(() => {});
    await this.page.waitForTimeout(300);
  }

  /**
   * Get a category item locator by name
   */
  getCategoryItem(categoryName: string): Locator {
    return this.page.getByText(categoryName, { exact: false }).first().locator('..');
  }

  /**
   * Get category details panel (after clicking on a category)
   */
  get categoryDetails(): Locator {
    return this.page.getByText(/category.*details|patterns/i).first();
  }
}
