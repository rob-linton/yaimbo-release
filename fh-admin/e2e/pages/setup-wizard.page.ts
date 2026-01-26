import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Setup Wizard.
 * Handles the multi-step first-run configuration flow.
 */
export class SetupWizardPage {
  readonly page: Page;

  // Step indicators
  readonly stepIndicators: Locator;

  // Step 0: Account Link
  readonly emailInput: Locator;
  readonly passwordInput: Locator;
  readonly createAccountButton: Locator;
  readonly loginButton: Locator;
  readonly accountLinkedMessage: Locator;

  // Step 1: TLS Configuration
  readonly domainInput: Locator;
  readonly checkDnsButton: Locator;
  readonly getCertificateButton: Locator;
  readonly skipTlsButton: Locator;
  readonly dnsVerifiedMessage: Locator;
  readonly certIssuedMessage: Locator;

  // Step 2: Complete
  readonly completeButton: Locator;
  readonly setupCompleteMessage: Locator;

  // Navigation
  readonly continueButton: Locator;
  readonly backButton: Locator;

  // Status messages
  readonly loadingIndicator: Locator;
  readonly errorMessage: Locator;
  readonly successMessage: Locator;

  constructor(page: Page) {
    this.page = page;

    // Step indicators - use Flutter semantics identifiers with fallbacks
    // Flutter Web sets flt-semantics-identifier attribute from Semantics.identifier
    this.stepIndicators = page.locator('[flt-semantics-identifier^="setup-step-"]');

    // Step 0: Account
    this.emailInput = page.locator('[flt-semantics-identifier="setup-email-input"]').or(
      page.locator('input[type="email"]').or(page.locator('input').filter({ hasText: '' }).first())
    );
    this.passwordInput = page.locator('[flt-semantics-identifier="setup-password-input"]').or(
      page.locator('input[type="password"]')
    );
    this.createAccountButton = page.locator('[flt-semantics-identifier="setup-create-account-button"]').or(
      page.locator('button:has-text("Create Account")')
    );
    this.loginButton = page.locator('[flt-semantics-identifier="setup-login-button"]').or(
      page.locator('button:has-text("Login")').or(page.locator('button:has-text("Sign In")'))
    );
    this.accountLinkedMessage = page.locator('text=Account Linked').or(
      page.locator('text=account linked').or(page.locator('text=Successfully linked'))
    );

    // Step 1: TLS
    this.domainInput = page.locator('[flt-semantics-identifier="setup-domain-input"]').or(
      page.locator('input[placeholder*="domain"]').or(page.locator('input[placeholder*="Domain"]'))
    );
    this.checkDnsButton = page.locator('[flt-semantics-identifier="setup-check-dns-button"]').or(
      page.locator('button:has-text("Check DNS")').or(page.locator('button:has-text("Verify DNS")'))
    );
    this.getCertificateButton = page.locator('[flt-semantics-identifier="setup-get-cert-button"]').or(
      page.locator('button:has-text("Get Certificate")').or(page.locator('button:has-text("Request Certificate")'))
    );
    this.skipTlsButton = page.locator('[flt-semantics-identifier="setup-skip-tls-button"]').or(
      page.locator('button:has-text("Skip")').or(page.locator('text=Skip for now'))
    );
    this.dnsVerifiedMessage = page.locator('text=DNS verified').or(
      page.locator('text=DNS configured').or(page.locator('text=DNS is correctly configured'))
    );
    this.certIssuedMessage = page.locator('text=Certificate issued').or(
      page.locator('text=certificate').filter({ hasText: /issued|active|success/i })
    );

    // Step 2: Complete
    this.completeButton = page.locator('[flt-semantics-identifier="setup-complete-button"]').or(
      page.locator('button:has-text("Complete Setup")').or(page.locator('button:has-text("Finish")'))
    );
    this.setupCompleteMessage = page.locator('text=Setup Complete').or(
      page.locator('text=setup complete').or(page.locator('text=ready to use'))
    );

    // Navigation
    this.continueButton = page.locator('[flt-semantics-identifier="setup-continue-button"]').or(
      page.locator('button:has-text("Continue")').or(page.locator('button:has-text("Next")'))
    );
    this.backButton = page.locator('[flt-semantics-identifier="setup-back-button"]').or(
      page.locator('button:has-text("Back")').or(page.locator('button:has-text("Previous")'))
    );

    // Status
    this.loadingIndicator = page.locator('[flt-semantics-identifier="loading"]').or(
      page.locator('.loading, .spinner, [role="progressbar"]')
    );
    this.errorMessage = page.locator('[flt-semantics-identifier="setup-error"]').or(
      page.locator('.error, [role="alert"]').filter({ hasText: /error|failed/i })
    );
    this.successMessage = page.locator('[flt-semantics-identifier="setup-success"]').or(
      page.locator('.success').filter({ hasText: /success|complete/i })
    );
  }

  /**
   * Navigate to the app (should redirect to setup wizard if not initialized)
   */
  async goto(): Promise<void> {
    await this.page.goto('/');
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Check if we're on the setup wizard
   */
  async isOnSetupWizard(): Promise<boolean> {
    // Check for setup wizard indicators
    const welcomeText = await this.page.locator('text=Welcome').isVisible().catch(() => false);
    const setupText = await this.page.locator('text=Setup').isVisible().catch(() => false);
    return welcomeText || setupText;
  }

  /**
   * Step 0: Link existing account
   */
  async linkExistingAccount(email: string, password: string): Promise<void> {
    await this.emailInput.fill(email);
    await this.passwordInput.fill(password);
    await this.loginButton.click();

    // Wait for account linked confirmation
    await this.accountLinkedMessage.waitFor({ state: 'visible', timeout: 10000 });
  }

  /**
   * Step 0: Create new account
   */
  async createNewAccount(email: string, password: string): Promise<void> {
    await this.emailInput.fill(email);
    await this.passwordInput.fill(password);
    await this.createAccountButton.click();

    // Note: May need to wait for email verification
  }

  /**
   * Step 1: Configure TLS with ACME
   */
  async configureTls(domain: string): Promise<void> {
    await this.domainInput.fill(domain);
    await this.checkDnsButton.click();

    // Wait for DNS verification
    await this.dnsVerifiedMessage.waitFor({ state: 'visible', timeout: 30000 });

    // Request certificate
    await this.getCertificateButton.click();

    // Wait for certificate
    await this.certIssuedMessage.waitFor({ state: 'visible', timeout: 60000 });
  }

  /**
   * Step 1: Skip TLS configuration
   */
  async skipTlsConfiguration(): Promise<void> {
    await this.skipTlsButton.click();
  }

  /**
   * Move to next step
   */
  async continueToNextStep(): Promise<void> {
    await this.continueButton.click();
    // Wait for page transition
    await this.page.waitForTimeout(500);
  }

  /**
   * Complete the setup
   */
  async completeSetup(): Promise<void> {
    await this.completeButton.click();

    // Wait for redirect to dashboard
    await this.page.waitForURL('/', { timeout: 15000 });
  }

  /**
   * Full wizard flow: link account + skip TLS
   */
  async completeWizardQuick(email: string, password: string): Promise<void> {
    // Step 0: Link account
    await this.linkExistingAccount(email, password);

    // Move to TLS step
    await this.continueToNextStep();

    // Step 1: Skip TLS
    await this.skipTlsConfiguration();

    // Complete
    await this.completeSetup();
  }

  /**
   * Full wizard flow: link account + configure TLS
   */
  async completeWizardFull(email: string, password: string, domain: string): Promise<void> {
    // Step 0: Link account
    await this.linkExistingAccount(email, password);

    // Move to TLS step
    await this.continueToNextStep();

    // Step 1: Configure TLS
    await this.configureTls(domain);

    // Complete
    await this.completeSetup();
  }

  /**
   * Assert we completed setup and are on dashboard
   */
  async assertSetupComplete(): Promise<void> {
    await expect(this.page).toHaveURL('/');
  }
}
