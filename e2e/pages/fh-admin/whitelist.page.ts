import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the Global Whitelist screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class WhitelistPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/whitelist');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Whitelist').or(this.page.locator('text=Global Whitelist')).first();
  }

  // Add entry form
  get addButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="add-whitelist-button"]').or(
      this.page.locator('button').filter({ hasText: /add|new/i })
    );
  }

  get entryInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-entry-input"]').or(
      this.page.locator('text=IP').or(this.page.locator('text=CIDR')).locator('..').locator('input')
    );
  }

  get noteInput(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-note-input"]').or(
      this.page.locator('text=Note').locator('..').locator('input, textarea')
    );
  }

  get submitButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-submit-button"]').or(
      this.page.locator('button').filter({ hasText: /save|add|submit/i })
    );
  }

  // Entry type selector
  get typeIpOption(): Locator {
    return this.page.locator('text=IP Address').or(this.page.locator('text=Single IP'));
  }

  get typeCidrOption(): Locator {
    return this.page.locator('text=CIDR').or(this.page.locator('text=IP Range'));
  }

  // Whitelist entries list
  get entriesList(): Locator {
    return this.page.locator('[flt-semantics-identifier="whitelist-entries"]').or(
      this.page.locator('[role="list"]').first()
    );
  }

  get entryItems(): Locator {
    return this.page.locator('[flt-semantics-identifier*="whitelist-entry-"]').or(
      this.entriesList.locator('[role="listitem"]')
    );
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
      this.page.locator('text=success').or(this.page.locator('text=added'))
    );
  }

  // Error message
  get errorMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="error-message"]').or(
      this.page.locator('text=error').or(this.page.locator('text=failed'))
    );
  }

  // Empty state
  get emptyState(): Locator {
    return this.page.locator('[flt-semantics-identifier="empty-state"]').or(
      this.page.locator('text=No whitelist entries').or(this.page.locator('text=Empty'))
    );
  }

  // Actions

  /**
   * Get entry row by IP/CIDR
   */
  getEntryRow(entry: string): Locator {
    return this.page.locator(`[flt-semantics-identifier="whitelist-entry-${entry}"]`).or(
      this.page.locator(`text=${entry}`).locator('..').locator('..')
    );
  }

  /**
   * Click add button to start adding entry
   */
  async clickAdd(): Promise<void> {
    await this.addButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Add an IP to the whitelist
   */
  async addIp(ip: string, note?: string): Promise<void> {
    await this.clickAdd();

    // Select IP type if visible
    if (await this.typeIpOption.isVisible().catch(() => false)) {
      await this.typeIpOption.click();
    }

    await flutterFill(this.page, this.entryInput, ip);

    if (note) {
      await flutterFill(this.page, this.noteInput, note);
    }

    await this.submitButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Add a CIDR range to the whitelist
   */
  async addCidr(cidr: string, note?: string): Promise<void> {
    await this.clickAdd();

    // Select CIDR type if visible
    if (await this.typeCidrOption.isVisible().catch(() => false)) {
      await this.typeCidrOption.click();
    }

    await flutterFill(this.page, this.entryInput, cidr);

    if (note) {
      await flutterFill(this.page, this.noteInput, note);
    }

    await this.submitButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Remove an entry from the whitelist
   */
  async removeEntry(entry: string): Promise<void> {
    const row = this.getEntryRow(entry);
    const deleteButton = row.locator('button').filter({ hasText: /delete|remove/i }).or(
      row.locator('[data-icon="delete"]')
    );
    await deleteButton.click();

    // Confirm if dialog appears
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Delete'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }

    await this.page.waitForTimeout(500);
  }

  /**
   * Edit entry note
   */
  async editEntryNote(entry: string, note: string): Promise<void> {
    const row = this.getEntryRow(entry);
    const editButton = row.locator('button').filter({ hasText: /edit/i });
    await editButton.click();

    await flutterFill(this.page, this.noteInput, note);
    await this.submitButton.click();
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
   * Assert whitelist page is displayed
   */
  async assertWhitelistDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get entry count
   */
  async getEntryCount(): Promise<number> {
    return this.entryItems.count();
  }

  /**
   * Check if an entry exists
   */
  async hasEntry(entry: string): Promise<boolean> {
    const row = this.getEntryRow(entry);
    return row.isVisible().catch(() => false);
  }

  /**
   * Check if whitelist is empty
   */
  async isEmpty(): Promise<boolean> {
    return this.emptyState.isVisible().catch(() => false);
  }
}
