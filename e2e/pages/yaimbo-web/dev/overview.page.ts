/**
 * Developer Overview Page Object for yaimbo-web
 *
 * The developer dashboard with high-level analytics and quick actions.
 */

import { Page, Locator } from '@playwright/test';
import { flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboDevOverviewPage {
  readonly page: Page;
  readonly pageTitle: Locator;
  readonly totalCustomers: Locator;
  readonly totalLicenses: Locator;
  readonly activeLicenses: Locator;
  readonly recentAttacks: Locator;
  readonly customersLink: Locator;
  readonly licensesLink: Locator;
  readonly analyticsLink: Locator;
  readonly attackMapLink: Locator;
  readonly generateLink: Locator;

  constructor(page: Page) {
    this.page = page;
    this.pageTitle = page.locator('flt-semantics:has-text("Overview"), flt-semantics:has-text("Developer Dashboard")');
    this.totalCustomers = page.locator('flt-semantics:has-text("Customers")');
    this.totalLicenses = page.locator('flt-semantics:has-text("Total Licenses")');
    this.activeLicenses = page.locator('flt-semantics:has-text("Active")');
    this.recentAttacks = page.locator('flt-semantics:has-text("Attacks")');
    this.customersLink = page.locator('flt-semantics:has-text("Customers")[role="button"], flt-semantics[role="link"]:has-text("Customers")');
    this.licensesLink = page.locator('flt-semantics:has-text("Licenses")[role="button"], flt-semantics[role="link"]:has-text("Licenses")');
    this.analyticsLink = page.locator('flt-semantics:has-text("Analytics")[role="button"], flt-semantics[role="link"]:has-text("Analytics")');
    this.attackMapLink = page.locator('flt-semantics:has-text("Attack Map")[role="button"], flt-semantics[role="link"]:has-text("Attacks")');
    this.generateLink = page.locator('flt-semantics:has-text("Generate")[role="button"], flt-semantics[role="link"]:has-text("Generate")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/dev');
    await waitForFlutterLoad(this.page);
  }

  async clickCustomers(): Promise<void> {
    await flutterClick(this.customersLink);
  }

  async clickLicenses(): Promise<void> {
    await flutterClick(this.licensesLink);
  }

  async clickAnalytics(): Promise<void> {
    await flutterClick(this.analyticsLink);
  }

  async clickAttackMap(): Promise<void> {
    await flutterClick(this.attackMapLink);
  }

  async clickGenerate(): Promise<void> {
    await flutterClick(this.generateLink);
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
    await this.pageTitle.waitFor({ state: 'visible', timeout: 10000 });
  }
}
