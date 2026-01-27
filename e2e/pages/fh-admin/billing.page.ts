import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Billing screen (Agency tier only).
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class BillingPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/billing');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Billing').first();
  }

  // Tabs
  get overviewTab(): Locator {
    return this.page.locator('text=Overview');
  }

  get tenantsTab(): Locator {
    return this.page.locator('text=Tenants');
  }

  get settingsTab(): Locator {
    return this.page.locator('text=Settings');
  }

  // Overview stats
  get totalRevenueStat(): Locator {
    return this.page.locator('text=Total Revenue').or(this.page.locator('text=Total')).locator('..');
  }

  get tenantCountStat(): Locator {
    return this.page.locator('text=Tenants').locator('..');
  }

  get currentPeriodStat(): Locator {
    return this.page.locator('text=Current Period').locator('..');
  }

  // Tenant billing table
  get tenantBillingTable(): Locator {
    return this.page.locator('[flt-semantics-identifier="billing-table"]').or(
      this.page.locator('table').first()
    );
  }

  // Export buttons
  get exportCsvButton(): Locator {
    return this.page.locator('text=Export CSV').or(this.page.locator('text=CSV'));
  }

  get exportJsonButton(): Locator {
    return this.page.locator('text=Export JSON').or(this.page.locator('text=JSON'));
  }

  // Calculate button
  get calculateButton(): Locator {
    return this.page.locator('text=Calculate').or(this.page.locator('text=Recalculate'));
  }

  // Archive button
  get archiveButton(): Locator {
    return this.page.locator('text=Archive').or(this.page.locator('text=Archive Month'));
  }

  // Period selector
  get periodSelector(): Locator {
    return this.page.locator('text=Period').locator('..').locator('select, [role="combobox"]');
  }

  // Billing configuration (Settings tab)
  get billingEnabledToggle(): Locator {
    return this.page.locator('text=Billing Enabled').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get currencySelector(): Locator {
    return this.page.locator('text=Currency').locator('..').locator('select, [role="combobox"]');
  }

  // Overage configuration
  get bandwidthOverageEnabledToggle(): Locator {
    return this.page.locator('text=Bandwidth Overage').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get bandwidthOveragePriceInput(): Locator {
    return this.page.locator('text=Price per GB').locator('..').locator('input');
  }

  get rpsOverageEnabledToggle(): Locator {
    return this.page.locator('text=RPS Overage').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get rpsOveragePriceInput(): Locator {
    return this.page.locator('text=Price per 100 RPS').locator('..').locator('input');
  }

  // Invoice configuration
  get companyNameInput(): Locator {
    return this.page.locator('text=Company Name').locator('..').locator('input');
  }

  get companyAddressInput(): Locator {
    return this.page.locator('text=Company Address').locator('..').locator('textarea, input');
  }

  get companyEmailInput(): Locator {
    return this.page.locator('text=Company Email').locator('..').locator('input');
  }

  get invoicePrefixInput(): Locator {
    return this.page.locator('text=Invoice Prefix').locator('..').locator('input');
  }

  get paymentTermsInput(): Locator {
    return this.page.locator('text=Payment Terms').locator('..').locator('input');
  }

  // Quota presets pricing
  get presetPricing(): Locator {
    return this.page.locator('text=Preset Pricing').locator('..');
  }

  // Send invoice button (per tenant)
  getSendInvoiceButton(tenantId: string): Locator {
    return this.page.locator(`text=${tenantId}`).locator('..').locator('..').locator('button').filter({ hasText: /send.*invoice/i });
  }

  // Send all invoices button
  get sendAllInvoicesButton(): Locator {
    return this.page.locator('text=Send All Invoices').or(this.page.locator('text=Send All'));
  }

  // View history button
  get viewHistoryButton(): Locator {
    return this.page.locator('text=View History').or(this.page.locator('text=History'));
  }

  // Save button
  get saveButton(): Locator {
    return this.page.locator('button').filter({ hasText: /save/i });
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('[flt-semantics-identifier="loading"]').or(
      this.page.locator('role=progressbar')
    );
  }

  // Success message
  get successMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="success-message"]').or(
      this.page.locator('text=success').or(this.page.locator('text=saved'))
    );
  }

  // Error message
  get errorMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="error-message"]').or(
      this.page.locator('text=error').or(this.page.locator('text=failed'))
    );
  }

  // Agency tier required message
  get agencyRequiredMessage(): Locator {
    return this.page.locator('text=Agency tier').or(this.page.locator('text=requires Agency'));
  }

  // Actions

  /**
   * Switch to Overview tab
   */
  async selectOverviewTab(): Promise<void> {
    await this.overviewTab.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Switch to Tenants tab
   */
  async selectTenantsTab(): Promise<void> {
    await this.tenantsTab.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Switch to Settings tab
   */
  async selectSettingsTab(): Promise<void> {
    await this.settingsTab.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Select billing period
   */
  async selectPeriod(period: string): Promise<void> {
    await this.periodSelector.click();
    await this.page.locator(`text=${period}`).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Export billing data as CSV
   */
  async exportCsv(): Promise<void> {
    await this.exportCsvButton.click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Export billing data as JSON
   */
  async exportJson(): Promise<void> {
    await this.exportJsonButton.click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Recalculate billing for all tenants
   */
  async calculateBilling(): Promise<void> {
    await this.calculateButton.click();
    await this.page.waitForTimeout(2000);
  }

  /**
   * Archive current month's billing
   */
  async archiveMonth(): Promise<void> {
    await this.archiveButton.click();
    // Confirm dialog
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Archive'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(1000);
  }

  /**
   * Toggle billing enabled
   */
  async toggleBillingEnabled(): Promise<void> {
    await this.billingEnabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set currency
   */
  async setCurrency(currency: string): Promise<void> {
    await this.currencySelector.click();
    await this.page.locator(`text=${currency}`).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle bandwidth overage
   */
  async toggleBandwidthOverage(): Promise<void> {
    await this.bandwidthOverageEnabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set bandwidth overage price
   */
  async setBandwidthOveragePrice(centsPerGb: number): Promise<void> {
    await flutterFill(this.page, this.bandwidthOveragePriceInput, centsPerGb.toString());
  }

  /**
   * Toggle RPS overage
   */
  async toggleRpsOverage(): Promise<void> {
    await this.rpsOverageEnabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set RPS overage price
   */
  async setRpsOveragePrice(centsPer100Rps: number): Promise<void> {
    await flutterFill(this.page, this.rpsOveragePriceInput, centsPer100Rps.toString());
  }

  /**
   * Set company name for invoices
   */
  async setCompanyName(name: string): Promise<void> {
    await flutterFill(this.page, this.companyNameInput, name);
  }

  /**
   * Set company address for invoices
   */
  async setCompanyAddress(address: string): Promise<void> {
    await flutterFill(this.page, this.companyAddressInput, address);
  }

  /**
   * Set company email for invoices
   */
  async setCompanyEmail(email: string): Promise<void> {
    await flutterFill(this.page, this.companyEmailInput, email);
  }

  /**
   * Send invoice to a specific tenant
   */
  async sendInvoice(tenantId: string): Promise<void> {
    await this.getSendInvoiceButton(tenantId).click();
    // Confirm dialog if present
    const confirmButton = this.page.locator('text=Send').last();
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(1000);
  }

  /**
   * Send invoices to all tenants
   */
  async sendAllInvoices(): Promise<void> {
    await this.sendAllInvoicesButton.click();
    // Confirm dialog
    const confirmButton = this.page.locator('text=Send All').or(this.page.locator('text=Confirm'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(2000);
  }

  /**
   * View billing history
   */
  async viewHistory(): Promise<void> {
    await this.viewHistoryButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Save billing settings
   */
  async save(): Promise<void> {
    await this.saveButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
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
   * Assert billing page is displayed
   */
  async assertBillingDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Check if Agency tier is required (feature not available)
   */
  async isAgencyRequired(): Promise<boolean> {
    return this.agencyRequiredMessage.isVisible().catch(() => false);
  }

  /**
   * Get total revenue value
   */
  async getTotalRevenue(): Promise<string> {
    const text = await this.totalRevenueStat.textContent();
    const match = text?.match(/\$[\d,]+\.?\d*/);
    return match ? match[0] : '$0';
  }

  /**
   * Get tenant billing data
   */
  async getTenantBillingRow(tenantId: string): Promise<{
    basePrice: string;
    overages: string;
    total: string;
  }> {
    const row = this.page.locator(`text=${tenantId}`).locator('..').locator('..');
    const cells = row.locator('td, [role="cell"]');
    return {
      basePrice: await cells.nth(1).textContent() || '$0',
      overages: await cells.nth(2).textContent() || '$0',
      total: await cells.nth(3).textContent() || '$0',
    };
  }
}
