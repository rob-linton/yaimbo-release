/**
 * Licenses Page Object for yaimbo-web Customer Portal
 *
 * Displays customer's licenses with details and actions.
 */

import { Page, Locator } from '@playwright/test';
import { flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboLicensesPage {
  readonly page: Page;
  readonly pageTitle: Locator;
  readonly licenseCards: Locator;
  readonly activeLicenses: Locator;
  readonly expiredLicenses: Locator;
  readonly upgradeButton: Locator;
  readonly downloadButton: Locator;
  readonly releaseButton: Locator;
  readonly noLicensesMessage: Locator;

  constructor(page: Page) {
    this.page = page;
    this.pageTitle = page.locator('flt-semantics:has-text("My Licenses"), flt-semantics:has-text("Licenses")');
    this.licenseCards = page.locator('flt-semantics[role="article"], flt-semantics:has-text("License")');
    this.activeLicenses = page.locator('flt-semantics:has-text("Active")');
    this.expiredLicenses = page.locator('flt-semantics:has-text("Expired")');
    this.upgradeButton = page.locator('flt-semantics[role="button"]:has-text("Upgrade")');
    this.downloadButton = page.locator('flt-semantics[role="button"]:has-text("Download")');
    this.releaseButton = page.locator('flt-semantics[role="button"]:has-text("Release")');
    this.noLicensesMessage = page.locator('flt-semantics:has-text("No licenses"), flt-semantics:has-text("Purchase")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/portal/licenses');
    await waitForFlutterLoad(this.page);
  }

  async getLicenseCount(): Promise<number> {
    await this.page.waitForTimeout(500);
    const cards = await this.licenseCards.all();
    return cards.length;
  }

  async clickLicense(index: number): Promise<void> {
    const cards = await this.licenseCards.all();
    if (index < cards.length) {
      await flutterClick(cards[index]);
    }
  }

  async clickDownload(index: number = 0): Promise<void> {
    const downloadButtons = await this.downloadButton.all();
    if (index < downloadButtons.length) {
      await flutterClick(downloadButtons[index]);
    }
  }

  async clickRelease(index: number = 0): Promise<void> {
    const releaseButtons = await this.releaseButton.all();
    if (index < releaseButtons.length) {
      await flutterClick(releaseButtons[index]);
    }
  }

  async hasActiveLicenses(): Promise<boolean> {
    return this.activeLicenses.isVisible();
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
    await this.pageTitle.waitFor({ state: 'visible', timeout: 10000 });
  }
}
