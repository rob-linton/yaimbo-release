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
    return this.page.locator('[flt-semantics-identifier="settings-global-tab"]');
  }

  get tenantSettingsTab(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-tenant-tab"]');
  }

  // Tenant selector dropdown (in tenant settings tab)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-tenant-selector"]');
  }

  // Default Settings option (super admin only)
  get defaultSettingsOption(): Locator {
    return this.page.locator('text=Default Settings');
  }

  // GeoIP settings (Global Settings tab)
  get geoipAccountIdInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-geoip-account-id"]');
  }

  get geoipLicenseKeyInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-geoip-license-key"]');
  }

  get geoipDownloadButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-geoip-download-button"]');
  }

  get geoipLoadButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-geoip-load-button"]');
  }

  get geoipStatusBadge(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-geoip-status"]');
  }

  // Config fields - supports both tenant config (settings-config-*) and global defaults (settings-global-*)
  get deadUpstreamCooldownInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-dead_upstream_cooldown"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-dead_upstream_cooldown"]')
    );
  }

  get failuresUntilDeadInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-failures_until_dead"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-failures_until_dead"]')
    );
  }

  get maxRetriesInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-max_retries"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-max_retries"]')
    );
  }

  get maxBodySizeInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-max_body_size"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-max_body_size"]')
    );
  }

  get healthCheckTimeoutInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-health_check_timeout"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-health_check_timeout"]')
    );
  }

  // Sticky session settings
  get wsStickyEnabledToggle(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-ws_sticky_enabled"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-ws_sticky_enabled"]')
    );
  }

  get wsStickyTtlInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-ws_sticky_ttl_seconds"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-ws_sticky_ttl_seconds"]')
    );
  }

  get httpStickyEnabledToggle(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-http_sticky_enabled"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-http_sticky_enabled"]')
    );
  }

  get httpStickyTtlInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-config-http_sticky_ttl_seconds"]').or(
      this.page.locator('[flt-semantics-identifier="settings-global-http_sticky_ttl_seconds"]')
    );
  }

  // Quota settings (super admin only, Agency tier)
  get quotaPresetSelector(): Locator {
    // In Flutter Web, the preset selector is a button with text "Preset {CurrentPreset}"
    return this.page.getByRole('button', { name: /^Preset/i });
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
    // For tenant view, the save button appears when config is dirty
    // Use role=button to avoid matching tabpanel with same identifier
    return this.page.getByRole('button', { name: /^Save All$/i }).or(
      this.page.getByRole('button', { name: /^Save$/i })
    );
  }

  get saveGeoipButton(): Locator {
    // Use fallback: find Save button within the GeoIP Database section
    // The Semantics identifier doesn't work for FilledButton
    return this.page.locator('[flt-semantics-identifier="settings-geoip-save-button"]').or(
      this.page.getByRole('group', { name: /GeoIP Database/i }).getByRole('button', { name: 'Save' })
    );
  }

  get saveConfigButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="settings-tenant-save-button"]');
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
    await this.page.waitForTimeout(500); // Let Flutter fully render dropdown
    // Use menuitem role for Flutter Web dropdown items
    await this.page.getByRole('menuitem', { name: tenantId }).click();
    await this.page.waitForLoadState('networkidle');
    await this.page.waitForTimeout(500); // Let Flutter render new content
  }

  /**
   * Select Default Settings (super admin only)
   */
  async selectDefaultSettings(): Promise<void> {
    await this.tenantSelector.click();
    await this.page.waitForTimeout(500); // Let Flutter fully render dropdown
    // Use menuitem role for Flutter Web dropdown items
    await this.page.getByRole('menuitem', { name: 'Default Settings' }).click();
    await this.page.waitForLoadState('networkidle');
    await this.page.waitForTimeout(500); // Let Flutter render new content
  }

  /**
   * Set GeoIP credentials
   */
  async setGeoipCredentials(accountId: string, licenseKey: string): Promise<void> {
    // Scroll to the GeoIP section first
    await this.geoipAccountIdInput.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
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
    // Scroll to the element first since it may be below the fold
    await this.deadUpstreamCooldownInput.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300); // Let Flutter settle
    await flutterFill(this.page, this.deadUpstreamCooldownInput, seconds.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set failures until dead
   */
  async setFailuresUntilDead(count: number): Promise<void> {
    await this.failuresUntilDeadInput.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
    await flutterFill(this.page, this.failuresUntilDeadInput, count.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set max retries
   */
  async setMaxRetries(count: number): Promise<void> {
    await this.maxRetriesInput.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
    await flutterFill(this.page, this.maxRetriesInput, count.toString());
    await this.page.keyboard.press('Enter');
  }

  /**
   * Set max body size
   */
  async setMaxBodySize(bytes: number): Promise<void> {
    await this.maxBodySizeInput.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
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
    await this.quotaPresetSelector.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
    await this.quotaPresetSelector.click();
    await this.page.waitForTimeout(500); // Let Flutter render dropdown
    // Use menuitem role for Flutter Web dropdown items
    await this.page.getByRole('menuitem', { name: preset }).click();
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
    // Scroll to save button (it appears in header when config is dirty)
    await this.saveButton.scrollIntoViewIfNeeded();
    await this.page.waitForTimeout(300);
    // Use force: true to bypass Flutter's pointer event interception
    await this.saveButton.click({ force: true });
    await this.page.waitForLoadState('networkidle');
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
