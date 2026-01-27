import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Domains management screen.
 */
export class DomainsPage {
  readonly page: Page;

  // List view elements
  readonly addButton: Locator;
  readonly searchInput: Locator;
  readonly domainTable: Locator;
  readonly loadingIndicator: Locator;
  readonly emptyState: Locator;

  // Add domain dialog
  readonly domainInput: Locator;
  readonly tenantSelect: Locator;
  readonly submitButton: Locator;
  readonly cancelButton: Locator;

  // Domain row elements
  readonly verifyButton: Locator;
  readonly configureButton: Locator;
  readonly deleteButton: Locator;

  // DNS verification
  readonly dnsInstructions: Locator;
  readonly dnsToken: Locator;
  readonly checkDnsButton: Locator;
  readonly verifiedBadge: Locator;
  readonly unverifiedBadge: Locator;

  // TLS configuration
  readonly tlsModeSelect: Locator;
  readonly acmeEmailInput: Locator;
  readonly requestCertButton: Locator;
  readonly uploadCertButton: Locator;
  readonly certStatusBadge: Locator;

  // Dialogs
  readonly confirmDialog: Locator;
  readonly confirmButton: Locator;

  // Notifications
  readonly successMessage: Locator;
  readonly errorMessage: Locator;

  constructor(page: Page) {
    this.page = page;

    // List view - use Flutter semantics identifiers only
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.addButton = page.locator('[flt-semantics-identifier="domains-add-button"]');
    this.searchInput = page.locator('[flt-semantics-identifier="domains-search-input"]');
    this.domainTable = page.locator('[flt-semantics-identifier="domains-table"]');
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]');
    this.emptyState = page.locator('[flt-semantics-identifier="empty-state"]');

    // Add domain form
    this.domainInput = page.locator('[flt-semantics-identifier="domain-input"]');
    this.tenantSelect = page.locator('[flt-semantics-identifier="domain-tenant-select"]');
    this.submitButton = page.locator('[flt-semantics-identifier="domain-submit-button"]');
    this.cancelButton = page.locator('[flt-semantics-identifier="domain-cancel-button"]');

    // Domain actions
    this.verifyButton = page.locator('[flt-semantics-identifier="domain-verify-button"]');
    this.configureButton = page.locator('[flt-semantics-identifier="domain-configure-button"]');
    this.deleteButton = page.locator('[flt-semantics-identifier="domain-delete-button"]');

    // DNS verification
    this.dnsInstructions = page.locator('[flt-semantics-identifier="dns-instructions"]');
    this.dnsToken = page.locator('[flt-semantics-identifier="dns-token"]');
    this.checkDnsButton = page.locator('[flt-semantics-identifier="check-dns-button"]');
    this.verifiedBadge = page.locator('[flt-semantics-identifier="verified-badge"]');
    this.unverifiedBadge = page.locator('[flt-semantics-identifier="unverified-badge"]');

    // TLS configuration
    this.tlsModeSelect = page.locator('[flt-semantics-identifier="tls-mode-select"]');
    this.acmeEmailInput = page.locator('[flt-semantics-identifier="acme-email-input"]');
    this.requestCertButton = page.locator('[flt-semantics-identifier="request-cert-button"]');
    this.uploadCertButton = page.locator('[flt-semantics-identifier="upload-cert-button"]');
    this.certStatusBadge = page.locator('[flt-semantics-identifier="cert-status-badge"]');

    // Dialogs
    this.confirmDialog = page.locator('[flt-semantics-identifier="confirm-dialog"]');
    this.confirmButton = page.locator('[flt-semantics-identifier="confirm-button"]');

    // Notifications
    this.successMessage = page.locator('[flt-semantics-identifier="success-message"]');
    this.errorMessage = page.locator('[flt-semantics-identifier="error-message"]');
  }

  /**
   * Navigate to domains list
   */
  async goto(): Promise<void> {
    await this.page.goto('/domains');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Wait for domain list to load
   */
  async waitForList(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Get domain row by domain name
   */
  getDomainRow(domain: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="domain-row-${domain}"]`);
  }

  /**
   * Click add domain button
   */
  async clickAdd(): Promise<void> {
    await this.addButton.click();
  }

  /**
   * Add a new domain
   */
  async addDomain(domain: string, tenantId?: string): Promise<void> {
    await this.clickAdd();

    // Wait for dialog/form
    await this.domainInput.waitFor({ state: 'visible' });

    await flutterFill(this.page, this.domainInput, domain);

    if (tenantId) {
      await this.tenantSelect.click();
      await this.page.locator(`[flt-semantics-identifier="tenant-option-${tenantId}"]`).click();
    }

    await this.submitButton.click();
  }

  /**
   * Click verify button for a domain
   */
  async clickVerify(domain: string): Promise<void> {
    const row = this.getDomainRow(domain);
    await row.locator('[data-testid="domain-verify-button"], button:has-text("Verify")').click();
  }

  /**
   * Initiate DNS verification for a domain
   */
  async initiateDnsVerification(domain: string): Promise<void> {
    await this.clickVerify(domain);

    // Wait for DNS instructions to appear
    await this.dnsInstructions.waitFor({ state: 'visible' });
  }

  /**
   * Check DNS verification status
   */
  async checkDnsStatus(): Promise<void> {
    await this.checkDnsButton.click();
  }

  /**
   * Delete a domain
   */
  async deleteDomain(domain: string): Promise<void> {
    const row = this.getDomainRow(domain);
    await row.locator('[data-testid="domain-delete-button"], button:has-text("Delete")').click();

    // Confirm deletion
    await this.confirmDialog.waitFor({ state: 'visible' });
    await this.confirmButton.click();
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
   * Search for a domain
   */
  async search(query: string): Promise<void> {
    await flutterFill(this.page, this.searchInput, query);
    await this.page.waitForTimeout(500);
  }

  /**
   * Assert domain exists in list
   */
  async assertDomainInList(domain: string): Promise<void> {
    const row = this.getDomainRow(domain);
    await expect(row).toBeVisible();
  }

  /**
   * Assert domain does not exist in list
   */
  async assertDomainNotInList(domain: string): Promise<void> {
    const row = this.getDomainRow(domain);
    await expect(row).not.toBeVisible();
  }

  /**
   * Assert domain is verified
   */
  async assertDomainVerified(domain: string): Promise<void> {
    const row = this.getDomainRow(domain);
    const badge = row.locator('.badge, .chip').filter({ hasText: /verified/i });
    await expect(badge).toBeVisible();
  }

  /**
   * Count domains in list
   */
  async getDomainCount(): Promise<number> {
    const rows = this.page.locator('[flt-semantics-identifier^="domain-row-"], tr[data-domain], [role="row"]').filter({
      has: this.page.locator('td, [role="cell"]')
    });
    return await rows.count();
  }
}
