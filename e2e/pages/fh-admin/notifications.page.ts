import { Page, Locator, expect } from '@playwright/test';

/**
 * Page Object Model for the Notifications screen.
 * Uses text-based locators for Flutter Web CanvasKit rendering.
 */
export class NotificationsPage {
  readonly page: Page;

  constructor(page: Page) {
    this.page = page;
  }

  // Navigation
  async goto(): Promise<void> {
    await this.page.goto('/notifications');
    await this.page.waitForLoadState('networkidle');
  }

  // Header and title
  get pageTitle(): Locator {
    return this.page.locator('text=Notifications').first();
  }

  // Notification badge in sidebar (unread count)
  get unreadBadge(): Locator {
    return this.page.locator('[flt-semantics-identifier="notification-badge"]').or(
      this.page.locator('text=Notifications').locator('..').locator('.badge, .chip')
    );
  }

  // Notification list
  get notificationList(): Locator {
    return this.page.locator('[flt-semantics-identifier="notification-list"]').or(
      this.page.locator('[role="list"]').first()
    );
  }

  // Individual notification items
  get notificationItems(): Locator {
    return this.page.locator('[flt-semantics-identifier*="notification-item"]').or(
      this.notificationList.locator('[role="listitem"]')
    );
  }

  // Mark all as read button
  get markAllReadButton(): Locator {
    return this.page.locator('text=Mark All Read').or(this.page.locator('text=Mark All as Read'));
  }

  // Filter options
  get showUnreadOnly(): Locator {
    return this.page.locator('text=Unread Only').or(this.page.locator('text=Show Unread'));
  }

  get showAll(): Locator {
    return this.page.locator('text=Show All').or(this.page.locator('text=All Notifications'));
  }

  // Empty state
  get emptyState(): Locator {
    return this.page.locator('[flt-semantics-identifier="empty-state"]').or(
      this.page.locator('text=No notifications').or(this.page.locator('text=No new notifications'))
    );
  }

  // Loading indicator
  get loadingIndicator(): Locator {
    return this.page.locator('[flt-semantics-identifier="loading"]').or(
      this.page.locator('role=progressbar')
    );
  }

  // Pagination
  get loadMoreButton(): Locator {
    return this.page.locator('text=Load More').or(this.page.locator('text=Show More'));
  }

  // Actions

  /**
   * Get notification item by index
   */
  getNotificationItem(index: number): Locator {
    return this.notificationItems.nth(index);
  }

  /**
   * Get notification item by text content
   */
  getNotificationByText(text: string): Locator {
    return this.page.locator(`text=${text}`).locator('..').locator('..');
  }

  /**
   * Click on a notification
   */
  async clickNotification(index: number): Promise<void> {
    await this.getNotificationItem(index).click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Mark a specific notification as read
   */
  async markAsRead(index: number): Promise<void> {
    const notification = this.getNotificationItem(index);
    const markReadButton = notification.locator('button').filter({ hasText: /mark.*read/i });
    if (await markReadButton.isVisible().catch(() => false)) {
      await markReadButton.click();
    } else {
      // Clicking may mark as read
      await notification.click();
    }
    await this.page.waitForTimeout(500);
  }

  /**
   * Dismiss/delete a notification
   */
  async dismissNotification(index: number): Promise<void> {
    const notification = this.getNotificationItem(index);
    const dismissButton = notification.locator('button').filter({ has: this.page.locator('[data-icon="close"], text=×') });
    await dismissButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Mark all notifications as read
   */
  async markAllAsRead(): Promise<void> {
    await this.markAllReadButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Filter to show only unread notifications
   */
  async filterUnreadOnly(): Promise<void> {
    await this.showUnreadOnly.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Show all notifications (remove filter)
   */
  async filterShowAll(): Promise<void> {
    await this.showAll.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Load more notifications
   */
  async loadMore(): Promise<void> {
    await this.loadMoreButton.click();
    await this.page.waitForTimeout(500);
  }

  /**
   * Wait for notifications to load
   */
  async waitForLoad(): Promise<void> {
    await this.loadingIndicator.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
  }

  /**
   * Assert notifications page is displayed
   */
  async assertNotificationsDisplayed(): Promise<void> {
    await expect(this.pageTitle).toBeVisible();
  }

  /**
   * Get notification count
   */
  async getNotificationCount(): Promise<number> {
    return this.notificationItems.count();
  }

  /**
   * Get unread count from badge
   */
  async getUnreadCount(): Promise<number> {
    const badgeText = await this.unreadBadge.textContent();
    const match = badgeText?.match(/(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  /**
   * Check if there are any notifications
   */
  async hasNotifications(): Promise<boolean> {
    const isEmpty = await this.emptyState.isVisible().catch(() => false);
    return !isEmpty;
  }

  /**
   * Check if a notification is unread
   */
  async isNotificationUnread(index: number): Promise<boolean> {
    const notification = this.getNotificationItem(index);
    // Check for unread indicator (e.g., bold text, unread badge, background color)
    const hasUnreadIndicator = await notification.locator('.unread, [data-unread="true"]').isVisible().catch(() => false);
    return hasUnreadIndicator;
  }

  /**
   * Get notification type (quota_breach, quota_warning, etc.)
   */
  async getNotificationType(index: number): Promise<string> {
    const notification = this.getNotificationItem(index);
    const text = await notification.textContent();
    if (text?.toLowerCase().includes('breach')) return 'quota_breach';
    if (text?.toLowerCase().includes('warning')) return 'quota_warning';
    if (text?.toLowerCase().includes('health')) return 'upstream_unhealthy';
    return 'unknown';
  }

  /**
   * Get tenant ID from notification
   */
  async getNotificationTenantId(index: number): Promise<string | null> {
    const notification = this.getNotificationItem(index);
    const text = await notification.textContent();
    // Try to extract tenant ID from notification text
    const match = text?.match(/tenant[:\s]+([a-z0-9-]+)/i);
    return match ? match[1] : null;
  }
}
