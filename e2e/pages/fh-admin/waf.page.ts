import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the WAF/OWASP CRS screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class WafPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/waf');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=WAF / OWASP CRS').first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Mode selector buttons
  get modeOff(): Locator {
    return this.page.locator('text=Off').first();
  }

  get modeWarn(): Locator {
    return this.page.locator('text=Warn').first();
  }

  get modeBlock(): Locator {
    return this.page.locator('text=Block').first();
  }

  // Performance tier selector
  get tierEssential(): Locator {
    return this.page.locator('text=Essential').first();
  }

  get tierBalanced(): Locator {
    return this.page.locator('text=Balanced').first();
  }

  get tierComprehensive(): Locator {
    return this.page.locator('text=Comprehensive').first();
  }

  // Paranoia level
  get paranoiaLevel1(): Locator {
    return this.page.locator('text=PL1').or(this.page.locator('text=Level 1'));
  }

  get paranoiaLevel2(): Locator {
    return this.page.locator('text=PL2').or(this.page.locator('text=Level 2'));
  }

  get paranoiaLevel3(): Locator {
    return this.page.locator('text=PL3').or(this.page.locator('text=Level 3'));
  }

  get paranoiaLevel4(): Locator {
    return this.page.locator('text=PL4').or(this.page.locator('text=Level 4'));
  }

  // Anomaly threshold
  get anomalyThresholdInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="anomaly-threshold-input"]').or(
      this.page.locator('text=Anomaly Threshold').locator('..').locator('input')
    );
  }

  // Categories panel
  get categoriesPanel(): Locator {
    return this.page.locator('text=Categories').first().locator('..');
  }

  // Recent blocks panel
  get recentBlocksPanel(): Locator {
    return this.page.locator('text=Recent Blocks').first().locator('..');
  }

  // Stats cards
  get totalBlockedStat(): Locator {
    return this.page.locator('text=Total Blocked').locator('..');
  }

  get totalWarnedStat(): Locator {
    return this.page.locator('text=Total Warned').locator('..');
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
   * Set WAF mode
   */
  async setMode(mode: 'off' | 'warn' | 'block'): Promise<void> {
    switch (mode) {
      case 'off':
        await this.modeOff.click();
        break;
      case 'warn':
        await this.modeWarn.click();
        break;
      case 'block':
        await this.modeBlock.click();
        break;
    }
    await this.page.waitForTimeout(500); // Wait for mode change
  }

  /**
   * Set performance tier
   */
  async setTier(tier: 'essential' | 'balanced' | 'comprehensive'): Promise<void> {
    switch (tier) {
      case 'essential':
        await this.tierEssential.click();
        break;
      case 'balanced':
        await this.tierBalanced.click();
        break;
      case 'comprehensive':
        await this.tierComprehensive.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Set paranoia level (1-4)
   */
  async setParanoiaLevel(level: 1 | 2 | 3 | 4): Promise<void> {
    const locators = [this.paranoiaLevel1, this.paranoiaLevel2, this.paranoiaLevel3, this.paranoiaLevel4];
    await locators[level - 1].click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle a category
   */
  async toggleCategory(categoryName: string): Promise<void> {
    const categoryRow = this.page.locator(`text=${categoryName}`).first().locator('..');
    const toggle = categoryRow.locator('input[type="checkbox"], [role="switch"]').first();
    await toggle.click();
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    // Wait for content to appear
    await this.page.waitForSelector('text=WAF, text=OWASP, text=Categories, text=Mode', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
  }

  /**
   * Assert WAF page is displayed
   */
  async assertWafDisplayed(): Promise<void> {
    const hasWafContent = await this.page.locator('text=WAF').or(this.page.locator('text=OWASP')).first().isVisible();
    expect(hasWafContent).toBeTruthy();
  }

  /**
   * Get current mode (if visible as badge/indicator)
   */
  async getCurrentMode(): Promise<string> {
    // Look for mode indicators
    for (const mode of ['off', 'warn', 'block']) {
      const indicator = this.page.locator(`text=${mode.toUpperCase()}`).first();
      if (await indicator.isVisible().catch(() => false)) {
        // Check if it's selected/active
        const parent = indicator.locator('..');
        const isActive = await parent.evaluate((el) => {
          return el.classList.contains('selected') ||
                 el.getAttribute('aria-selected') === 'true' ||
                 getComputedStyle(el).backgroundColor !== 'transparent';
        }).catch(() => false);
        if (isActive) return mode;
      }
    }
    return 'unknown';
  }
}
