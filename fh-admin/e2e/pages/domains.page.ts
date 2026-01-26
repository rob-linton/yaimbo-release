import { Page, Locator, expect } from '@playwright/test';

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

    // List view - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.addButton = page.locator('[flt-semantics-identifier="domains-add-button"]').or(
      page.locator('button:has-text("Add Domain")').or(page.locator('button:has-text("Register Domain")'))
    );
    this.searchInput = page.locator('[flt-semantics-identifier="domains-search-input"]').or(
      page.locator('input[placeholder*="Search"]')
    );
    this.domainTable = page.locator('[flt-semantics-identifier="domains-table"]').or(
      page.locator('table, [role="table"]')
    );
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]').or(
      page.locator('.loading, [role="progressbar"]')
    );
    this.emptyState = page.locator('[flt-semantics-identifier="empty-state"]').or(
      page.locator('text=No domains').or(page.locator('text=Add your first'))
    );

    // Add domain form
    this.domainInput = page.locator('[data-testid="domain-input"]').or(
      page.locator('input[name="domain"]').or(page.locator('input[placeholder*="domain"]'))
    );
    this.tenantSelect = page.locator('[data-testid="domain-tenant-select"]').or(
      page.locator('select').filter({ hasText: /tenant/i })
    );
    this.submitButton = page.locator('[data-testid="domain-submit-button"]').or(
      page.locator('button[type="submit"]').or(page.locator('button:has-text("Add"), button:has-text("Create")'))
    );
    this.cancelButton = page.locator('[data-testid="domain-cancel-button"]').or(
      page.locator('button:has-text("Cancel")')
    );

    // Domain actions
    this.verifyButton = page.locator('[data-testid="domain-verify-button"]').or(
      page.locator('button:has-text("Verify")')
    );
    this.configureButton = page.locator('[data-testid="domain-configure-button"]').or(
      page.locator('button:has-text("Configure")')
    );
    this.deleteButton = page.locator('[data-testid="domain-delete-button"]').or(
      page.locator('button:has-text("Delete")')
    );

    // DNS verification
    this.dnsInstructions = page.locator('[data-testid="dns-instructions"]').or(
      page.locator('text=CNAME').or(page.locator('text=DNS'))
    );
    this.dnsToken = page.locator('[data-testid="dns-token"]').or(
      page.locator('code, .token')
    );
    this.checkDnsButton = page.locator('[data-testid="check-dns-button"]').or(
      page.locator('button:has-text("Check DNS")').or(page.locator('button:has-text("Verify DNS")'))
    );
    this.verifiedBadge = page.locator('[data-testid="verified-badge"]').or(
      page.locator('.badge, .chip').filter({ hasText: /verified/i })
    );
    this.unverifiedBadge = page.locator('[data-testid="unverified-badge"]').or(
      page.locator('.badge, .chip').filter({ hasText: /unverified|pending/i })
    );

    // TLS configuration
    this.tlsModeSelect = page.locator('[data-testid="tls-mode-select"]').or(
      page.locator('select').filter({ hasText: /TLS|certificate|ACME/i })
    );
    this.acmeEmailInput = page.locator('[data-testid="acme-email-input"]').or(
      page.locator('input[type="email"]')
    );
    this.requestCertButton = page.locator('[data-testid="request-cert-button"]').or(
      page.locator('button:has-text("Request Certificate")').or(page.locator('button:has-text("Get Certificate")'))
    );
    this.uploadCertButton = page.locator('[data-testid="upload-cert-button"]').or(
      page.locator('button:has-text("Upload Certificate")')
    );
    this.certStatusBadge = page.locator('[data-testid="cert-status-badge"]').or(
      page.locator('.badge, .chip').filter({ hasText: /active|pending|expired|error/i })
    );

    // Dialogs
    this.confirmDialog = page.locator('[data-testid="confirm-dialog"]').or(
      page.locator('[role="dialog"], .dialog, .modal')
    );
    this.confirmButton = page.locator('[data-testid="confirm-button"]').or(
      page.locator('button:has-text("Confirm"), button:has-text("Yes"), button:has-text("Delete")')
    );

    // Notifications
    this.successMessage = page.locator('[data-testid="success-message"]').or(
      page.locator('.success, [role="alert"]').filter({ hasText: /success|added|verified|deleted/i })
    );
    this.errorMessage = page.locator('[data-testid="error-message"]').or(
      page.locator('.error, [role="alert"]').filter({ hasText: /error|failed/i })
    );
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
    return this.page.locator(`[flt-semantics-identifier="domain-row-${domain}"]`).or(
      this.page.locator(`tr:has-text("${domain}"), [role="row"]:has-text("${domain}")`)
    );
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

    await this.domainInput.fill(domain);

    if (tenantId) {
      await this.tenantSelect.selectOption(tenantId);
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
    await this.searchInput.fill(query);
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
