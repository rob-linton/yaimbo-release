import { Page, Locator, expect, APIRequestContext } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Global Whitelist functionality.
 * The whitelist is a sidebar panel on the Block Rules screen (/blocks).
 * Uses Semantics-based locators for Flutter Web accessibility.
 *
 * NOTE: Flutter Web CanvasKit has limited support for text input in modal dialogs.
 * For adding entries, use the API-based methods (addIpViaApi, addCidrViaApi)
 * which require an authToken. UI verification methods work correctly.
 */
export class WhitelistPage {
  readonly page: Page;
  private authToken: string | null = null;
  private tenantId: string | null = null;

  constructor(page: Page) {
    this.page = page;
  }

  /**
   * Set authentication context for API operations.
   * Required for addIp and addCidr methods.
   */
  setAuthContext(tenantId: string, authToken: string): void {
    this.tenantId = tenantId;
    this.authToken = authToken;
  }

  /**
   * Login and set auth context for API operations.
   * Convenience method that combines login and setAuthContext.
   */
  async loginAndSetAuth(tenantId: string, password: string): Promise<string> {
    const response = await this.page.request.post('http://localhost:8888/api/auth/login', {
      data: { tenant_id: tenantId, password }
    });

    if (!response.ok()) {
      throw new Error(`Login failed: ${response.status()} ${await response.text()}`);
    }

    const { token } = await response.json();
    this.setAuthContext(tenantId, token);
    return token;
  }

  // Navigation
  // Whitelist is part of the Block Rules screen (sidebar panel)
  async goto(): Promise<void> {
    await this.page.goto('/blocks');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title - using Semantics label
  get pageTitle(): Locator {
    return this.page.getByLabel('whitelist-card-title');
  }

  // Fallback: text-based locator for page title
  get pageTitleText(): Locator {
    return this.page.getByText('IP Whitelist', { exact: false }).first();
  }

  // The block rules page title
  get blockRulesTitle(): Locator {
    return this.page.getByText('Block Rules', { exact: false }).first();
  }

  // Add entry button - using Flutter Semantics identifier
  get addButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-add-entry-button"]');
  }

  // Dialog elements - when add whitelist dialog is open
  get dialogTitle(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-dialog-title"]');
  }

  // Fallback: text-based dialog title
  get dialogTitleText(): Locator {
    return this.page.getByText('Add Whitelist Entry', { exact: false });
  }

  get typeSelector(): Locator {
    return this.page.getByText('Entry Type', { exact: false });
  }

  get typeIpOption(): Locator {
    return this.page.getByText('IP Address', { exact: true }).or(
      this.page.getByText('Single IP')
    );
  }

  get typeCidrOption(): Locator {
    return this.page.getByText('CIDR Range', { exact: true }).or(
      this.page.getByText('CIDR', { exact: true })
    );
  }

  // Input fields using Flutter Semantics identifiers
  get entryInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-value-input"]');
  }

  get noteInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-note-input"]');
  }

  // Fallback: textbox locators
  get entryInputFallback(): Locator {
    return this.page.getByRole('textbox').first();
  }

  get noteInputFallback(): Locator {
    return this.page.getByLabel('Note', { exact: false }).or(
      this.page.getByRole('textbox').nth(1)
    );
  }

  // Submit button using Flutter Semantics identifier
  get submitButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-add-button"]');
  }

  // Fallback: text-based submit button
  // In Flutter Web, the button text is directly accessible via getByText
  get submitButtonFallback(): Locator {
    return this.page.getByText('Add to Whitelist', { exact: true }).or(
      this.page.getByRole('button', { name: /add to whitelist/i })
    );
  }

  get cancelButton(): Locator {
    return this.page.getByRole('button', { name: /cancel/i });
  }

  // Whitelist empty state using Flutter Semantics identifier
  get emptyState(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-empty-state"]');
  }

  // Fallback: text-based empty state
  get emptyStateText(): Locator {
    return this.page.getByText('No whitelist entries', { exact: false });
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('role=progressbar');
  }

  // Actions

  /**
   * Get whitelist entry by value (searches for text in the whitelist section)
   */
  getEntryRow(value: string): Locator {
    // Strip ip: or cidr: prefix if present
    const cleanValue = value.replace(/^(ip|cidr):/, '');
    return this.page.getByText(cleanValue, { exact: false });
  }

  /**
   * Get remove button for a specific entry using Flutter Semantics identifier
   */
  getRemoveButton(value: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="whitelist-remove-${value}"]`);
  }

  /**
   * Click the add button in the whitelist card
   *
   * NOTE: In Flutter Web CanvasKit, the whitelist card's semantics are merged into a single DOM node.
   * We click at the top-right position of the card where the add button (+) is visually located.
   */
  async clickAdd(): Promise<void> {
    // Try flt-semantics-identifier for add button first (in case Flutter Web changes behavior)
    const addBtn = this.addButton;
    const addBtnVisible = await addBtn.isVisible().catch(() => false);

    if (addBtnVisible) {
      await addBtn.click();
    } else {
      // Flutter Web merges semantics, so we find the whitelist card and click on the add button position
      // The add button (+) is in the top-right corner of the card header
      const whitelistCard = this.page.locator('[flt-semantics-identifier="whitelist-card-title"]');
      await whitelistCard.waitFor({ state: 'visible', timeout: 5000 });

      // Get the card's bounding box
      const box = await whitelistCard.boundingBox();
      if (box) {
        // Click on the top-right area where the add button is (padding: 16px + icon area)
        // The add button is approximately at x: width - 30, y: 25 from the card's top-left
        await this.page.mouse.click(box.x + box.width - 30, box.y + 25);
      } else {
        throw new Error('Could not get whitelist card bounding box');
      }
    }

    await this.page.waitForTimeout(500);
    // Wait for dialog to appear
    const dialogVisible = await this.dialogTitle.isVisible().catch(() => false) ||
                          await this.dialogTitleText.isVisible().catch(() => false);
    if (!dialogVisible) {
      await this.page.waitForTimeout(500);
    }
  }

  /**
   * Add an IP to the whitelist via API.
   * This is the recommended method as Flutter Web modal dialogs have text input limitations.
   * Requires setAuthContext() to be called first.
   */
  async addIp(ip: string, note?: string): Promise<void> {
    if (!this.authToken || !this.tenantId) {
      throw new Error('Auth context not set. Call setAuthContext(tenantId, token) first.');
    }

    const response = await this.page.request.post(
      `http://localhost:8888/api/tenants/${this.tenantId}/whitelist`,
      {
        headers: { 'Authorization': `Bearer ${this.authToken}` },
        data: { type: 'ip', value: ip, note: note || undefined }
      }
    );

    if (!response.ok()) {
      throw new Error(`Failed to add IP to whitelist: ${response.status()} ${await response.text()}`);
    }

    // Refresh the page to see the new entry
    await this.page.reload();
    await this.waitForLoad();
  }

  /**
   * Add a CIDR range to the whitelist via API.
   * This is the recommended method as Flutter Web modal dialogs have text input limitations.
   * Requires setAuthContext() to be called first.
   */
  async addCidr(cidr: string, note?: string): Promise<void> {
    if (!this.authToken || !this.tenantId) {
      throw new Error('Auth context not set. Call setAuthContext(tenantId, token) first.');
    }

    const response = await this.page.request.post(
      `http://localhost:8888/api/tenants/${this.tenantId}/whitelist`,
      {
        headers: { 'Authorization': `Bearer ${this.authToken}` },
        data: { type: 'cidr', value: cidr, note: note || undefined }
      }
    );

    if (!response.ok()) {
      throw new Error(`Failed to add CIDR to whitelist: ${response.status()} ${await response.text()}`);
    }

    // Refresh the page to see the new entry
    await this.page.reload();
    await this.waitForLoad();
  }

  /**
   * Remove an entry from the whitelist via API.
   * Uses API approach for reliability with Flutter Web CanvasKit.
   */
  async removeEntry(entry: string): Promise<void> {
    if (!this.authToken || !this.tenantId) {
      throw new Error('Auth context not set. Call setAuthContext(tenantId, token) first.');
    }

    // Encode the entry for URL (e.g., "ip:192.168.1.1" or "cidr:10.0.0.0/8")
    const encodedEntry = encodeURIComponent(entry);

    const response = await this.page.request.delete(
      `http://localhost:8888/api/tenants/${this.tenantId}/whitelist/${encodedEntry}`,
      {
        headers: { 'Authorization': `Bearer ${this.authToken}` }
      }
    );

    if (!response.ok()) {
      throw new Error(`Failed to remove whitelist entry: ${response.status()} ${await response.text()}`);
    }

    // Refresh the page to see the change
    await this.page.reload();
    await this.waitForLoad();
  }

  /**
   * Edit entry note via API.
   * Uses PUT to update the entry metadata.
   */
  async editEntryNote(entry: string, note: string): Promise<void> {
    if (!this.authToken || !this.tenantId) {
      throw new Error('Auth context not set. Call setAuthContext(tenantId, token) first.');
    }

    // Encode the entry for URL (e.g., "ip:192.168.1.1" or "cidr:10.0.0.0/8")
    const encodedEntry = encodeURIComponent(entry);

    const response = await this.page.request.put(
      `http://localhost:8888/api/tenants/${this.tenantId}/whitelist/${encodedEntry}`,
      {
        headers: { 'Authorization': `Bearer ${this.authToken}` },
        data: { note }
      }
    );

    if (!response.ok()) {
      throw new Error(`Failed to update whitelist entry: ${response.status()} ${await response.text()}`);
    }

    // Refresh the page to see the change
    await this.page.reload();
    await this.waitForLoad();
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    // Wait for loading to complete
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    // Wait for page content
    await this.page.waitForSelector('text=/Block Rules|IP Whitelist/', {
      state: 'visible',
      timeout: 10000
    }).catch(() => {});
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for success message (snackbar)
   */
  async waitForSuccess(): Promise<void> {
    await this.page.getByText(/added|success|whitelist/i).waitFor({
      state: 'visible',
      timeout: 5000
    }).catch(() => {});
    await this.page.waitForTimeout(300);
  }

  /**
   * Wait for error message
   */
  async waitForError(): Promise<void> {
    await this.page.getByText(/error|failed|invalid/i).waitFor({
      state: 'visible',
      timeout: 5000
    }).catch(() => {});
  }

  /**
   * Assert whitelist section is displayed
   */
  async assertWhitelistDisplayed(): Promise<void> {
    // Check for the whitelist card using Semantics label or text
    const hasWhitelistCard = await this.pageTitle.isVisible().catch(() => false) ||
                             await this.pageTitleText.isVisible().catch(() => false);
    const hasBlockRulesTitle = await this.blockRulesTitle.isVisible().catch(() => false);
    expect(hasWhitelistCard || hasBlockRulesTitle).toBeTruthy();
  }

  /**
   * Get entry count from the whitelist banner text
   * The UI shows "X IPs, Y CIDRs" or "X IP, Y CIDR" in the banner
   * Example: "IP Whitelist Whitelisted IPs bypass ALL blocking rules 1 IP, 0 CIDRs"
   */
  async getEntryCount(): Promise<number> {
    try {
      // Wait a bit for UI to settle
      await this.page.waitForTimeout(500);

      // Strategy 1: Try to find the banner/header with the whitelist-card-title identifier
      const cardTitle = this.page.locator('[flt-semantics-identifier="whitelist-card-title"]');
      let bannerText = await cardTitle.getAttribute('aria-label').catch(() => null);

      // Strategy 2: Try [role="banner"] element
      if (!bannerText) {
        const bannerLocator = this.page.locator('[role="banner"]').filter({ hasText: /IP Whitelist/i });
        bannerText = await bannerLocator.getAttribute('aria-label').catch(() => null);
        if (!bannerText) {
          bannerText = await bannerLocator.textContent().catch(() => null);
        }
      }

      // Strategy 3: Use Playwright's getByRole to find the banner
      if (!bannerText) {
        const banner = this.page.getByRole('banner').filter({ hasText: /IP Whitelist/i });
        bannerText = await banner.textContent().catch(() => null);
      }

      if (bannerText) {
        // Normalize whitespace (aria-label may have newlines)
        bannerText = bannerText.replace(/\s+/g, ' ');

        // Match patterns like "2 IPs" or "1 IP" or "0 IPs"
        const ipMatch = bannerText.match(/(\d+)\s*IPs?/i);
        // Match patterns like "1 CIDR" or "3 CIDRs" or "0 CIDRs"
        const cidrMatch = bannerText.match(/(\d+)\s*CIDRs?/i);

        const ipCount = ipMatch ? parseInt(ipMatch[1], 10) : 0;
        const cidrCount = cidrMatch ? parseInt(cidrMatch[1], 10) : 0;
        return ipCount + cidrCount;
      }

      // Fallback: count visible button entries (IPs appear as buttons)
      const ipButtons = await this.page.locator('[role="button"]').filter({ hasText: /^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/ }).count();
      const cidrButtons = await this.page.locator('[role="button"]').filter({ hasText: /^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\/\d+/ }).count();

      return ipButtons + cidrButtons;
    } catch {
      return 0;
    }
  }

  /**
   * Check if an entry exists in the UI
   * Strips ip:/cidr: prefix and looks for the value in buttons or text
   */
  async hasEntry(entry: string): Promise<boolean> {
    // Strip ip: or cidr: prefix
    const cleanValue = entry.replace(/^(ip|cidr):/, '');

    // Wait a bit for UI to settle
    await this.page.waitForTimeout(300);

    // In Flutter Web, entries appear as buttons with the IP/CIDR value
    const buttonVisible = await this.page.getByRole('button', { name: cleanValue }).isVisible().catch(() => false);
    if (buttonVisible) return true;

    // Fallback to text search
    const textVisible = await this.page.getByText(cleanValue, { exact: false }).isVisible().catch(() => false);
    return textVisible;
  }

  /**
   * Check if whitelist is empty
   * Looks for "No whitelist entries" text or "0 IPs, 0 CIDRs" in banner
   */
  async isEmpty(): Promise<boolean> {
    // Wait a bit for UI to settle
    await this.page.waitForTimeout(300);

    // Try Semantics label first
    const semanticsEmpty = await this.emptyState.isVisible().catch(() => false);
    if (semanticsEmpty) return true;

    // Check for explicit empty state text
    const emptyTextVisible = await this.emptyStateText.isVisible().catch(() => false);
    if (emptyTextVisible) return true;

    // Strategy 1: Check whitelist-card-title aria-label
    const cardTitle = this.page.locator('[flt-semantics-identifier="whitelist-card-title"]');
    let bannerText = await cardTitle.getAttribute('aria-label').catch(() => null);

    // Strategy 2: Check [role="banner"] aria-label
    if (!bannerText) {
      const bannerLocator = this.page.locator('[role="banner"]').filter({ hasText: /IP Whitelist/i });
      bannerText = await bannerLocator.getAttribute('aria-label').catch(() => null);
      if (!bannerText) {
        bannerText = await bannerLocator.textContent().catch(() => null);
      }
    }

    // Strategy 3: Use Playwright's getByRole
    if (!bannerText) {
      const banner = this.page.getByRole('banner').filter({ hasText: /IP Whitelist/i });
      bannerText = await banner.textContent().catch(() => null);
    }

    if (bannerText) {
      // Normalize whitespace
      bannerText = bannerText.replace(/\s+/g, ' ');

      if (bannerText.includes('No whitelist entries')) return true;
      // Check if both IP and CIDR counts are 0
      const ipMatch = bannerText.match(/(\d+)\s*IPs?/i);
      const cidrMatch = bannerText.match(/(\d+)\s*CIDRs?/i);
      const ipCount = ipMatch ? parseInt(ipMatch[1], 10) : 0;
      const cidrCount = cidrMatch ? parseInt(cidrMatch[1], 10) : 0;
      if (ipCount === 0 && cidrCount === 0) return true;
    }

    return false;
  }
}
