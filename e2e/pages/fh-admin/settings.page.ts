import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Settings screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class SettingsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/settings');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Settings').first();
  }

  // Tabs
  get globalSettingsTab(): Locator {
    return this.page.locator('text=Global Settings').or(this.page.locator('text=Global'));
  }

  get tenantSettingsTab(): Locator {
    return this.page.locator('text=Tenant Settings').or(this.page.locator('text=Tenant'));
  }

  // Tenant selector dropdown (in tenant settings tab)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-tenant-selector"]').or(
      this.page.locator('text=Default Settings').or(this.page.locator('[role="combobox"]'))
    );
  }

  // Default Settings option (super admin only)
  get defaultSettingsOption(): Locator {
    return this.page.locator('text=Default Settings');
  }

  // GeoIP settings (Global Settings tab)
  get geoipAccountIdInput(): Locator {
    return this.page.locator('text=MaxMind Account ID').or(this.page.locator('text=Account ID'))
      .locator('..').locator('input');
  }

  get geoipLicenseKeyInput(): Locator {
    return this.page.locator('text=MaxMind License Key').or(this.page.locator('text=License Key'))
      .locator('..').locator('input');
  }

  get geoipDownloadButton(): Locator {
    return this.page.locator('text=Download').first();
  }

  get geoipLoadButton(): Locator {
    return this.page.locator('text=Load').or(this.page.locator('text=Load Database'));
  }

  get geoipStatusBadge(): Locator {
    return this.page.locator('text=ready').or(this.page.locator('text=loading')).or(this.page.locator('text=error'));
  }

  // Tenant Config fields (Tenant Settings tab)
  get deadUpstreamCooldownInput(): Locator {
    return this.page.locator('text=Dead Upstream Cooldown').locator('..').locator('input');
  }

  get failuresUntilDeadInput(): Locator {
    return this.page.locator('text=Failures Until Dead').locator('..').locator('input');
  }

  get maxRetriesInput(): Locator {
    return this.page.locator('text=Max Retries').locator('..').locator('input');
  }

  get maxBodySizeInput(): Locator {
    return this.page.locator('text=Max Body Size').locator('..').locator('input');
  }

  get healthCheckTimeoutInput(): Locator {
    return this.page.locator('text=Health Check Timeout').locator('..').locator('input');
  }

  // Sticky session settings
  get wsStickyEnabledToggle(): Locator {
    return this.page.locator('text=WebSocket Sticky').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get wsStickyTtlInput(): Locator {
    return this.page.locator('text=WebSocket Sticky TTL').locator('..').locator('input');
  }

  get httpStickyEnabledToggle(): Locator {
    return this.page.locator('text=HTTP Sticky').locator('..').locator('[role="switch"], input[type="checkbox"]');
  }

  get httpStickyTtlInput(): Locator {
    return this.page.locator('text=HTTP Sticky TTL').locator('..').locator('input');
  }

  // Quota settings (super admin only, Agency tier)
  get quotaPresetSelector(): Locator {
    return this.page.locator('text=Quota Preset').or(this.page.locator('text=Plan'))
      .locator('..').locator('select, [role="combobox"]');
  }

  get maxRoutesInput(): Locator {
    return this.page.locator('text=Max Routes').locator('..').locator('input');
  }

  get maxDomainsInput(): Locator {
    return this.page.locator('text=Max Domains').locator('..').locator('input');
  }

  get maxApiKeysInput(): Locator {
    return this.page.locator('text=Max API Keys').locator('..').locator('input');
  }

  // Metadata fields
  get companyNameInput(): Locator {
    return this.page.locator('text=Company Name').locator('..').locator('input');
  }

  get contactEmailInput(): Locator {
    return this.page.locator('text=Contact Email').locator('..').locator('input');
  }

  // Profile settings
  get emailInput(): Locator {
    return this.page.locator('text=Email').first().locator('..').locator('input');
  }

  get currentPasswordInput(): Locator {
    return this.page.locator('text=Current Password').locator('..').locator('input');
  }

  get newPasswordInput(): Locator {
    return this.page.locator('text=New Password').locator('..').locator('input');
  }

  get confirmNewPasswordInput(): Locator {
    return this.page.locator('text=Confirm New Password').or(this.page.locator('text=Confirm Password'))
      .locator('..').locator('input');
  }

  // Save buttons
  get saveButton(): Locator {
    return this.page.locator('button').filter({ hasText: /save/i });
  }

  get saveGeoipButton(): Locator {
    return this.page.locator('text=Save GeoIP Settings').or(this.saveButton);
  }

  get saveConfigButton(): Locator {
    return this.page.locator('text=Save Config').or(this.saveButton);
  }

  get changePasswordButton(): Locator {
    return this.page.locator('text=Change Password');
  }

  // Notifications
  get successMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="success-message"]').or(
      this.page.locator('text=saved').or(this.page.locator('text=updated'))
    );
  }

  get errorMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="error-message"]').or(
      this.page.locator('text=error').or(this.page.locator('text=failed'))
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
   * Switch to Global Settings tab
   */
  async selectGlobalSettingsTab(): Promise<void> {
    await this.globalSettingsTab.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Switch to Tenant Settings tab
   */
  async selectTenantSettingsTab(): Promise<void> {
    await this.tenantSettingsTab.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Select a tenant (in tenant settings tab)
   */
  async selectTenant(tenantId: string): Promise<void> {
    await this.tenantSelector.click();
    await this.page.locator(`text=${tenantId}`).click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Select Default Settings (super admin only)
   */
  async selectDefaultSettings(): Promise<void> {
    await this.tenantSelector.click();
    await this.defaultSettingsOption.click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Set GeoIP credentials
   */
  async setGeoipCredentials(accountId: string, licenseKey: string): Promise<void> {
    await flutterFill(this.page, this.geoipAccountIdInput, accountId);
    await flutterFill(this.page, this.geoipLicenseKeyInput, licenseKey);
  }

  /**
   * Download GeoIP databases
   */
  async downloadGeoipDatabases(): Promise<void> {
    await this.geoipDownloadButton.click();
    // Wait for download to complete (this can take a while)
    await this.page.waitForTimeout(2000);
  }

  /**
   * Load GeoIP databases
   */
  async loadGeoipDatabases(): Promise<void> {
    await this.geoipLoadButton.click();
    await this.page.waitForTimeout(2000);
  }

  /**
   * Set dead upstream cooldown
   */
  async setDeadUpstreamCooldown(seconds: number): Promise<void> {
    await flutterFill(this.page, this.deadUpstreamCooldownInput, seconds.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set failures until dead
   */
  async setFailuresUntilDead(count: number): Promise<void> {
    await flutterFill(this.page, this.failuresUntilDeadInput, count.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set max retries
   */
  async setMaxRetries(count: number): Promise<void> {
    await flutterFill(this.page, this.maxRetriesInput, count.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set max body size
   */
  async setMaxBodySize(bytes: number): Promise<void> {
    await flutterFill(this.page, this.maxBodySizeInput, bytes.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Toggle WebSocket sticky sessions
   */
  async toggleWsSticky(): Promise<void> {
    await this.wsStickyEnabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle HTTP sticky sessions
   */
  async toggleHttpSticky(): Promise<void> {
    await this.httpStickyEnabledToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Select quota preset
   */
  async selectQuotaPreset(preset: 'Starter' | 'Growth' | 'Business' | 'Unlimited'): Promise<void> {
    await this.quotaPresetSelector.click();
    await this.page.locator(`text=${preset}`).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set company name in metadata
   */
  async setCompanyName(name: string): Promise<void> {
    await flutterFill(this.page, this.companyNameInput, name);
  }

  /**
   * Set contact email in metadata
   */
  async setContactEmail(email: string): Promise<void> {
    await flutterFill(this.page, this.contactEmailInput, email);
  }

  /**
   * Change password
   */
  async changePassword(currentPassword: string, newPassword: string): Promise<void> {
    await flutterFill(this.page, this.currentPasswordInput, currentPassword);
    await flutterFill(this.page, this.newPasswordInput, newPassword);
    await flutterFill(this.page, this.confirmNewPasswordInput, newPassword);
    await this.changePasswordButton.click();
  }

  /**
   * Save settings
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
   * Assert settings page is displayed
   */
  async assertSettingsDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get GeoIP status
   */
  async getGeoipStatus(): Promise<string> {
    const statuses = ['ready', 'loading', 'error', 'not_configured'];
    for (const status of statuses) {
      const indicator = this.page.locator(`text=${status}`);
      if (await indicator.isVisible().catch(() => false)) {
        return status;
      }
    }
    return 'unknown';
  }
}
