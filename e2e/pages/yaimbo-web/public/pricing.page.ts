/**
 * Pricing Page Object for yaimbo-web
 *
 * Displays pricing tiers with features comparison.
 */

import { Page, Locator } from '@playwright/test';
import { flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboPricingPage {
  readonly page: Page;
  readonly pageTitle: Locator;
  readonly freeTier: Locator;
  readonly personalTier: Locator;
  readonly professionalTier: Locator;
  readonly businessTier: Locator;
  readonly agencyTier: Locator;
  readonly faqSection: Locator;

  constructor(page: Page) {
    this.page = page;
    this.pageTitle = page.locator('flt-semantics:has-text("Pricing"), flt-semantics[aria-label*="Pricing"]');
    this.freeTier = page.locator('flt-semantics:has-text("Free")');
    this.personalTier = page.locator('flt-semantics:has-text("Personal")');
    this.professionalTier = page.locator('flt-semantics:has-text("Professional")');
    this.businessTier = page.locator('flt-semantics:has-text("Business")');
    this.agencyTier = page.locator('flt-semantics:has-text("Agency")');
    this.faqSection = page.locator('flt-semantics:has-text("FAQ"), flt-semantics:has-text("Questions")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/pricing');
    await waitForFlutterLoad(this.page);
  }

  async selectTier(tier: 'free' | 'personal' | 'professional' | 'business' | 'agency'): Promise<void> {
    const tierLocators = {
      free: this.freeTier,
      personal: this.personalTier,
      professional: this.professionalTier,
      business: this.businessTier,
      agency: this.agencyTier,
    };

    const selectButton = tierLocators[tier].locator('flt-semantics[role="button"]:has-text("Select"), flt-semantics[role="button"]:has-text("Choose")');
    await flutterClick(selectButton);
  }

  async getTierCount(): Promise<number> {
    // Count visible pricing cards
    const tiers = ['Free', 'Personal', 'Professional', 'Business', 'Agency'];
    let count = 0;
    for (const tier of tiers) {
      if (await this.page.locator(`flt-semantics:has-text("${tier}")`).first().isVisible()) {
        count++;
      }
    }
    return count;
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
    await this.pageTitle.waitFor({ state: 'visible', timeout: 10000 });
  }
}
