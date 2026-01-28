/**
 * Registration Page Object for yaimbo-web
 *
 * Handles the customer registration flow.
 */

import { Page, Locator } from '@playwright/test';
import { flutterFill, flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboRegisterPage {
  readonly page: Page;
  readonly emailInput: Locator;
  readonly passwordInput: Locator;
  readonly confirmPasswordInput: Locator;
  readonly registerButton: Locator;
  readonly loginLink: Locator;
  readonly termsCheckbox: Locator;
  readonly errorMessage: Locator;
  readonly successMessage: Locator;

  constructor(page: Page) {
    this.page = page;
    this.emailInput = page.locator('flt-semantics[aria-label*="Email"]');
    this.passwordInput = page.locator('flt-semantics[aria-label*="Password"]:not([aria-label*="Confirm"])').first();
    this.confirmPasswordInput = page.locator('flt-semantics[aria-label*="Confirm Password"], flt-semantics[aria-label*="Confirm"]');
    this.registerButton = page.locator('flt-semantics[role="button"]:has-text("Create Account"), flt-semantics[role="button"]:has-text("Register")');
    this.loginLink = page.locator('flt-semantics:has-text("Log In"), flt-semantics:has-text("Sign In")');
    this.termsCheckbox = page.locator('flt-semantics[role="checkbox"]');
    this.errorMessage = page.locator('flt-semantics[role="alert"], flt-semantics:has-text("Invalid"), flt-semantics:has-text("Error")');
    this.successMessage = page.locator('flt-semantics:has-text("Verification"), flt-semantics:has-text("email sent")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/register');
    await waitForFlutterLoad(this.page);
  }

  async register(email: string, password: string): Promise<void> {
    await flutterFill(this.page, this.emailInput, email);
    await flutterFill(this.page, this.passwordInput, password);

    // Some forms have confirm password
    if (await this.confirmPasswordInput.isVisible()) {
      await flutterFill(this.page, this.confirmPasswordInput, password);
    }

    // Accept terms if checkbox exists
    if (await this.termsCheckbox.isVisible()) {
      await flutterClick(this.termsCheckbox);
    }

    await flutterClick(this.registerButton);
  }

  async isShowingVerificationPending(): Promise<boolean> {
    await this.page.waitForTimeout(2000);
    return this.page.url().includes('/verification-pending') ||
           (await this.successMessage.isVisible());
  }

  async getErrorMessage(): Promise<string> {
    await this.page.waitForTimeout(500);
    const error = this.errorMessage.first();
    if (await error.isVisible()) {
      return (await error.textContent()) || '';
    }
    return '';
  }

  async waitForLoad(): Promise<void> {
    await waitForFlutterLoad(this.page);
    await this.registerButton.waitFor({ state: 'visible', timeout: 10000 });
  }
}
