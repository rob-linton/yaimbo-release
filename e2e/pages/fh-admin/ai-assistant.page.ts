import { Page, Locator, expect } from '@playwright/test';
import { flutterFill } from '../../helpers/flutter.helper';

/**
 * Page Object Model for the AI Assistant screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class AiAssistantPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/ai-assistant');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title - use Semantics identifier
  get pageTitle(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-page-title"]').first();
  }

  // Tenant selector (super admin only)
  get tenantSelector(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-tenant-selector"]').or(
      this.page.locator('text=Tenant:').locator('..').locator('select, [role="combobox"]')
    );
  }

  // Mode selector
  get modePlan(): Locator {
    return this.page.locator('text=Plan');
  }

  get modeAsk(): Locator {
    return this.page.locator('text=Ask');
  }

  get modeAuto(): Locator {
    return this.page.locator('text=Auto');
  }

  // Chat input - use native textarea directly (most reliable for fill/inputValue)
  get messageInput(): Locator {
    // Use the native textarea element - more reliable for fill/inputValue operations
    return this.page.locator('textarea[aria-label="Message"]').first();
  }

  // Send button - use Semantics identifier
  get sendButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-send-button"]').first();
  }

  // Messages container - use Semantics identifier
  get messagesContainer(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-messages"]').first();
  }

  // User message bubble
  get userMessages(): Locator {
    return this.page.locator('[flt-semantics-identifier*="user-message"]').or(
      this.page.locator('.user-message')
    );
  }

  // AI message bubble
  get aiMessages(): Locator {
    return this.page.locator('[flt-semantics-identifier*="ai-message"]').or(
      this.page.locator('.ai-message')
    );
  }

  // Thinking indicator
  get thinkingIndicator(): Locator {
    return this.page.locator('text=Thinking').or(this.page.locator('[flt-semantics-identifier="ai-thinking"]'));
  }

  // Pending actions panel
  get pendingActionsPanel(): Locator {
    return this.page.locator('text=Pending Actions').or(this.page.locator('text=Recommendations')).locator('..');
  }

  // Action cards
  get actionCards(): Locator {
    return this.page.locator('[flt-semantics-identifier*="action-card"]').or(
      this.pendingActionsPanel.locator('[role="button"]')
    );
  }

  // Apply action button
  getApplyButton(actionIndex: number = 0): Locator {
    return this.actionCards.nth(actionIndex).locator('text=Apply').or(
      this.actionCards.nth(actionIndex).locator('button').filter({ hasText: /apply|accept/i })
    );
  }

  // Reject action button
  getRejectButton(actionIndex: number = 0): Locator {
    return this.actionCards.nth(actionIndex).locator('text=Reject').or(
      this.actionCards.nth(actionIndex).locator('button').filter({ hasText: /reject|dismiss/i })
    );
  }

  // Undo button (for applied actions)
  get undoButton(): Locator {
    return this.page.locator('text=Undo').or(this.page.locator('button').filter({ hasText: /undo/i }));
  }

  // Health score display - use Semantics identifier
  get healthScore(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-health-score"]').first();
  }

  // Session history button - use Semantics identifier
  get historyButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-history"]').first();
  }

  // Clear session button - use Semantics identifier
  get clearSessionButton(): Locator {
    return this.page.locator('[flt-semantics-identifier="ai-clear-session"]').first();
  }

  // Proactive analysis panel
  get proactivePanel(): Locator {
    return this.page.locator('text=Proactive Analysis').or(this.page.locator('text=Proactive Monitoring')).locator('..');
  }

  // Proactive toggle
  get proactiveToggle(): Locator {
    return this.proactivePanel.locator('[role="switch"], input[type="checkbox"]');
  }

  // Proactive frequency selector
  get proactiveFrequency(): Locator {
    return this.page.locator('text=Frequency').locator('..').locator('select, [role="combobox"]');
  }

  // Trigger proactive analysis button
  get triggerProactiveButton(): Locator {
    return this.page.locator('text=Analyze Now').or(this.page.locator('text=Run Analysis'));
  }

  // API key input (admin settings)
  get apiKeyInput(): Locator {
    return this.page.locator('text=API Key').locator('..').locator('input');
  }

  // Save API key button
  get saveApiKeyButton(): Locator {
    return this.page.locator('text=Save API Key').or(this.page.locator('text=Save'));
  }

  // API key status indicator
  get apiKeyStatus(): Locator {
    return this.page.locator('text=API Key Configured').or(this.page.locator('text=No API Key'));
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('[flt-semantics-identifier="loading"]').or(
      this.page.locator('role=progressbar')
    );
  }

  // Error message
  get errorMessage(): Locator {
    return this.page.locator('[flt-semantics-identifier="error-message"]').or(
      this.page.locator('text=error').or(this.page.locator('text=failed'))
    );
  }

  // Actions

  /**
   * Select a tenant (super admin only)
   */
  async selectTenant(tenantId: string): Promise<void> {
    await this.tenantSelector.click();
    await this.page.locator(`text=${tenantId}`).click();
    await this.page.waitForLoadState('networkidle');
  }

  /**
   * Set AI mode
   */
  async setMode(mode: 'plan' | 'ask' | 'auto'): Promise<void> {
    switch (mode) {
      case 'plan':
        await this.modePlan.click();
        break;
      case 'ask':
        await this.modeAsk.click();
        break;
      case 'auto':
        await this.modeAuto.click();
        break;
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Send a message to the AI
   */
  async sendMessage(message: string): Promise<void> {
    await flutterFill(this.page, this.messageInput, message);
    await this.sendButton.click();
  }

  /**
   * Wait for AI response
   */
  async waitForResponse(): Promise<void> {
    // Wait for thinking indicator to appear and disappear
    await this.thinkingIndicator.waitFor({ state: 'visible', timeout: 5000 }).catch(() => {});
    await this.thinkingIndicator.waitFor({ state: 'hidden', timeout: 60000 });
  }

  /**
   * Apply a pending action
   */
  async applyAction(index: number = 0): Promise<void> {
    await this.getApplyButton(index).click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Reject a pending action
   */
  async rejectAction(index: number = 0): Promise<void> {
    await this.getRejectButton(index).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Undo the last applied action
   */
  async undoLastAction(): Promise<void> {
    await this.undoButton.click();
    await this.page.waitForTimeout(1000);
  }

  /**
   * Clear the current session
   */
  async clearSession(): Promise<void> {
    await this.clearSessionButton.click();
    // Confirm if dialog appears
    const confirmButton = this.page.locator('text=Confirm').or(this.page.locator('text=Clear'));
    if (await confirmButton.isVisible({ timeout: 2000 }).catch(() => false)) {
      await confirmButton.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * View session history
   */
  async viewHistory(): Promise<void> {
    await this.historyButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Toggle proactive analysis
   */
  async toggleProactive(): Promise<void> {
    await this.proactiveToggle.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Set proactive analysis frequency
   */
  async setProactiveFrequency(frequency: 'hourly' | 'daily' | 'weekly'): Promise<void> {
    await this.proactiveFrequency.click();
    await this.page.locator(`text=${frequency}`).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Trigger proactive analysis manually
   */
  async triggerProactiveAnalysis(): Promise<void> {
    await this.triggerProactiveButton.click();
    await this.waitForResponse();
  }

  /**
   * Set API key (admin only)
   */
  async setApiKey(apiKey: string): Promise<void> {
    await flutterFill(this.page, this.apiKeyInput, apiKey);
    await this.saveApiKeyButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for the page to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Assert AI Assistant page is displayed
   */
  async assertAiAssistantDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get the last AI message text
   */
  async getLastAiMessageText(): Promise<string> {
    const lastMessage = this.aiMessages.last();
    return (await lastMessage.textContent()) || '';
  }

  /**
   * Get pending actions count
   */
  async getPendingActionsCount(): Promise<number> {
    return this.actionCards.count();
  }

  /**
   * Get health score value
   */
  async getHealthScoreValue(): Promise<number> {
    const text = await this.healthScore.textContent();
    const match = text?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Check if API key is configured
   */
  async isApiKeyConfigured(): Promise<boolean> {
    const configuredText = this.page.locator('text=API Key Configured').or(this.page.locator('text=Configured'));
    return configuredText.isVisible().catch(() => false);
  }
}
