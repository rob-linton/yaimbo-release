/**
 * Home Page Object for yaimbo-web
 *
 * The public landing page with hero section and call-to-action.
 */

import { Page, Locator } from '@playwright/test';
import { flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboHomePage {
  readonly page: Page;
  readonly heroTitle: Locator;
  readonly heroSubtitle: Locator;
  readonly getStartedButton: Locator;
  readonly learnMoreButton: Locator;
  readonly loginLink: Locator;
  readonly featuresSection: Locator;
  readonly pricingLink: Locator;
  readonly docsLink: Locator;

  constructor(page: Page) {
    this.page = page;
    // Public page uses regular Flutter widgets
    this.heroTitle = page.locator('flt-semantics:has-text("Yaimbo"), flt-semantics[aria-label*="Yaimbo"]');
    this.heroSubtitle = page.locator('flt-semantics:has-text("reverse proxy"), flt-semantics:has-text("multi-tenant")');
    this.getStartedButton = page.locator('flt-semantics[role="button"]:has-text("Get Started"), flt-semantics[role="button"]:has-text("Start")');
    this.learnMoreButton = page.locator('flt-semantics[role="button"]:has-text("Learn More")');
    this.loginLink = page.locator('flt-semantics:has-text("Log In"), flt-semantics[role="button"]:has-text("Login")');
    this.featuresSection = page.locator('flt-semantics:has-text("Features")');
    this.pricingLink = page.locator('flt-semantics:has-text("Pricing")');
    this.docsLink = page.locator('flt-semantics:has-text("Docs"), flt-semantics:has-text("Documentation")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/');
    await waitForFlutterLoad(this.page);
  }

  async clickGetStarted(): Promise<void> {
    await flutterClick(this.getStartedButton);
  }

  async clickLogin(): Promise<void> {
    await flutterClick(this.loginLink);
  }

  async clickPricing(): Promise<void> {
    await flutterClick(this.pricingLink);
  }

  async clickDocs(): Promise<void> {
    await flutterClick(this.docsLink);
  }

  async isHeroVisible(): Promise<boolean> {
    return this.heroTitle.isVisible();
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
  }
}
