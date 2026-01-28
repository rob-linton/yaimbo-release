import { Page, Locator } from '@playwright/test';

/**
 * Helper functions for interacting with Flutter Web applications.
 * Flutter Web uses custom <flt-semantics> elements that don't support standard
 * form interactions like .fill() or .check().
 */

/**
 * Type text into a Flutter Web text field.
 * Works by clicking to focus, selecting all, then typing.
 *
 * For Flutter Web with modal dialogs, the modal barrier can intercept clicks.
 * We get the element's bounding box and click at its center coordinates.
 */
export async function flutterFill(page: Page, locator: Locator, text: string): Promise<void> {
  // Wait for the element to be visible
  await locator.waitFor({ state: 'visible', timeout: 5000 });
  await page.waitForTimeout(100); // Let Flutter render

  // Get the element's bounding box and click at its center
  const box = await locator.boundingBox();
  if (box) {
    // Click at the center of the element
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  } else {
    // Fallback: try regular click
    await locator.click({ force: true });
  }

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
 * Uses force: true to bypass Flutter Web's modal barrier which can intercept clicks.
 */
export async function flutterClick(locator: Locator): Promise<void> {
  await locator.click({ force: true });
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

/**
 * Set up yaimbo-web for E2E testing by bypassing the "Coming Soon" screen.
 * Call this before navigating to yaimbo-web pages.
 *
 * This sets a localStorage flag that tells the Flutter app to skip the
 * coming soon screen and show the real app.
 */
export async function setupYaimboBypass(page: Page, baseUrl: string): Promise<void> {
  // Navigate to base URL with bypass parameter first
  // This will set the localStorage flag and then we can navigate anywhere
  await page.goto(`${baseUrl}?e2e=1`);
  await page.waitForSelector('flutter-view', { state: 'visible', timeout: 15000 });
  await page.waitForLoadState('networkidle');
  // Give Flutter time to process the bypass and render
  await page.waitForTimeout(1000);
}
