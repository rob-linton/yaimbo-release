/**
 * Login Page Object for yaimbo-web
 *
 * Handles the customer login flow with email/password authentication.
 * Flutter Web uses <flt-semantics> elements which require special handling.
 */

import { Page, Locator } from '@playwright/test';
import { flutterFill, flutterClick, waitForFlutterLoad } from '../../../helpers/flutter.helper';

export class YaimboLoginPage {
  readonly page: Page;
  readonly emailInput: Locator;
  readonly passwordInput: Locator;
  readonly loginButton: Locator;
  readonly registerLink: Locator;
  readonly forgotPasswordLink: Locator;
  readonly errorMessage: Locator;

  constructor(page: Page) {
    this.page = page;
    // Flutter Web semantic tree elements
    this.emailInput = page.locator('flt-semantics[aria-label*="Email"]');
    this.passwordInput = page.locator('flt-semantics[aria-label*="Password"]');
    this.loginButton = page.locator('flt-semantics[role="button"]:has-text("Log In"), flt-semantics[role="button"]:has-text("Login")');
    this.registerLink = page.locator('flt-semantics:has-text("Create Account"), flt-semantics:has-text("Sign Up")');
    this.forgotPasswordLink = page.locator('flt-semantics:has-text("Forgot Password")');
    this.errorMessage = page.locator('flt-semantics[role="alert"], flt-semantics:has-text("Invalid"), flt-semantics:has-text("Error")');
  }

  async goto(): Promise<void> {
    await this.page.goto('/login');
    await waitForFlutterLoad(this.page);
  }

  async login(email: string, password: string): Promise<void> {
    await flutterFill(this.page, this.emailInput, email);
    await flutterFill(this.page, this.passwordInput, password);
    await flutterClick(this.loginButton);
  }

  async isLoggedIn(): Promise<boolean> {
    // After successful login, user should be redirected to dashboard
    await this.page.waitForTimeout(2000); // Wait for navigation
    return this.page.url().includes('/portal') || this.page.url().includes('/dashboard');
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
    await this.loginButton.waitFor({ state: 'visible', timeout: 10000 });
  }
}
