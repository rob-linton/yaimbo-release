import { Page, Locator } from '@playwright/test';

/**
 * Helper functions for interacting with Flutter Web applications.
 * Flutter Web uses custom <flt-semantics> elements that don't support standard
 * form interactions like .fill() or .check().
 */

/**
 * Type text into a Flutter Web text field.
 * Works by clicking to focus, selecting all, then typing.
 */
export async function flutterFill(page: Page, locator: Locator, text: string): Promise<void> {
  await locator.click();
  await page.waitForTimeout(100); // Small delay for focus
  // Select all existing text and replace (Ctrl+A on Windows/Linux, Meta+A on Mac)
  await page.keyboard.press('Control+a');
  await page.keyboard.press('Meta+a');
  await page.keyboard.type(text);
}

/**
 * Toggle a Flutter Web checkbox.
 * Works by clicking the element.
 */
export async function flutterCheck(locator: Locator): Promise<void> {
  await locator.click();
}

/**
 * Click a Flutter Web button.
 */
export async function flutterClick(locator: Locator): Promise<void> {
  await locator.click();
}

/**
 * Wait for Flutter app to be fully loaded.
 * Checks for the flutter-view element and waits for initial render.
 */
export async function waitForFlutterLoad(page: Page, timeout = 10000): Promise<void> {
  await page.waitForSelector('flutter-view', { state: 'visible', timeout });
  await page.waitForLoadState('networkidle');
  // Give Flutter time to render after network is idle
  await page.waitForTimeout(500);
}
