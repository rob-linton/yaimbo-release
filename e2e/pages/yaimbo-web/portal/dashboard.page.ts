/**
 * Customer Dashboard Page Object for yaimbo-web
 *
 * The main customer portal dashboard showing license overview and quick actions.
 */

import { Page, Locator } from '@playwright/test';
import { flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboDashboardPage {
  readonly page: Page;
  readonly welcomeMessage: Locator;
  readonly licensesSummary: Locator;
  readonly licensesLink: Locator;
  readonly upgradeButton: Locator;
  readonly settingsButton: Locator;
  readonly logoutButton: Locator;
  readonly activeLicenseCard: Locator;
  readonly noLicensesMessage: Locator;

  constructor(page: Page) {
    this.page = page;
    this.welcomeMessage = page.locator('flt-semantics:has-text("Welcome"), flt-semantics:has-text("Dashboard")');
    this.licensesSummary = page.locator('flt-semantics:has-text("License"), flt-semantics:has-text("Active")');
    this.licensesLink = page.locator('flt-semantics:has-text("Licenses"), flt-semantics:has-text("My Licenses")');
    this.upgradeButton = page.locator('flt-semantics[role="button"]:has-text("Upgrade")');
    this.settingsButton = page.locator('flt-semantics[role="button"]:has-text("Settings"), flt-semantics:has-text("Account")');
    this.logoutButton = page.locator('flt-semantics[role="button"]:has-text("Log Out"), flt-semantics[role="button"]:has-text("Logout")');
    this.activeLicenseCard = page.locator('flt-semantics:has-text("Active"):has-text("domains")');
    this.noLicensesMessage = page.locator('flt-semantics:has-text("No licenses"), flt-semantics:has-text("Get started")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/portal/dashboard');
    await waitForFlutterLoad(this.page);
  }

  async clickLicenses(): Promise<void> {
    await flutterClick(this.licensesLink);
  }

  async clickUpgrade(): Promise<void> {
    await flutterClick(this.upgradeButton);
  }

  async clickLogout(): Promise<void> {
    await flutterClick(this.logoutButton);
  }

  async hasActiveLicense(): Promise<boolean> {
    return this.activeLicenseCard.isVisible();
  }

  async isLoggedIn(): Promise<boolean> {
    // Dashboard page should be visible
    await this.page.waitForTimeout(1000);
    return this.welcomeMessage.isVisible();
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
    await this.welcomeMessage.waitFor({ state: 'visible', timeout: 10000 });
  }
}
