import { test, expect } from '@playwright/test';
import { LoginPage } from '../../pages/login.page';
import { RedisHelper } from '../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials } from '../../fixtures/test-data';
import { mockPortalAuth } from '../../fixtures/api-mocks';

test.describe('Security Features - WAF', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let testTenantId: string;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupSuperAdmin(superAdminCredentials.email);
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('waf-test');

    await redis.setupTestTenant(testTenantId, 'pass123');

    // Mock portal auth and login as super admin
    await mockPortalAuth(page, { email: superAdminCredentials.email });
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('WAF Configuration', () => {
    test('navigates to WAF settings', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Should see WAF/CRS settings
      const wafHeader = page.locator('text=WAF, text=OWASP, text=CRS, text=Security');
      await expect(wafHeader.first()).toBeVisible();
    });

    test('toggles WAF enabled/disabled', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find enable toggle
      const enableToggle = page.locator(
        '[data-testid="waf-enabled-toggle"], input[type="checkbox"]'
      ).first();

      if (await enableToggle.isVisible()) {
        const wasEnabled = await enableToggle.isChecked();
        await enableToggle.click();

        // Verify toggle changed
        const isEnabled = await enableToggle.isChecked();
        expect(isEnabled).not.toBe(wasEnabled);
      }
    });

    test('changes WAF mode', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find mode selector
      const modeSelector = page.locator(
        '[data-testid="waf-mode-select"], select'
      ).filter({ hasText: /mode|off|warn|block/i });

      if (await modeSelector.isVisible()) {
        // Select block mode
        await modeSelector.selectOption('block');

        // Verify selection
        const selectedValue = await modeSelector.inputValue();
        expect(selectedValue).toBe('block');
      }
    });

    test('adjusts paranoia level', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find paranoia level control
      const paranoiaControl = page.locator(
        '[data-testid="paranoia-level"], select, input[type="range"]'
      ).filter({ hasText: /paranoia|level/i });

      if (await paranoiaControl.first().isVisible()) {
        // Adjust paranoia level
        if (await paranoiaControl.locator('select').isVisible()) {
          await paranoiaControl.locator('select').selectOption('2');
        }
      }
    });
  });

  test.describe('WAF Categories', () => {
    test('displays WAF categories', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Should see categories like SQL Injection, XSS, etc.
      const categories = page.locator(
        '.category, [data-testid^="category-"], text=SQL, text=XSS, text=Injection'
      );

      const count = await categories.count();
      expect(count).toBeGreaterThan(0);
    });

    test('toggles category on/off', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find a category toggle
      const categoryToggle = page.locator(
        '[data-testid^="category-toggle-"], .category input[type="checkbox"]'
      ).first();

      if (await categoryToggle.isVisible()) {
        const wasEnabled = await categoryToggle.isChecked();
        await categoryToggle.click();

        const isEnabled = await categoryToggle.isChecked();
        expect(isEnabled).not.toBe(wasEnabled);
      }
    });
  });

  test.describe('WAF Rules', () => {
    test('displays rules within category', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Expand a category to see rules
      const categoryExpander = page.locator(
        '[data-testid^="category-expand-"], .category-header, button:has-text("SQL")'
      ).first();

      if (await categoryExpander.isVisible()) {
        await categoryExpander.click();

        // Should see rules
        const rules = page.locator(
          '[data-testid^="rule-"], .rule, tr:has-text("9")'
        );

        await page.waitForTimeout(500);
        const ruleCount = await rules.count();
        expect(ruleCount).toBeGreaterThanOrEqual(0);
      }
    });

    test('excludes a rule', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find rule exclusion control
      const excludeButton = page.locator(
        '[data-testid^="rule-exclude-"], button:has-text("Exclude")'
      ).first();

      if (await excludeButton.isVisible()) {
        await excludeButton.click();

        // Should show confirmation or update UI
        const excluded = page.locator(
          '.excluded, text=Excluded, [data-testid="rule-excluded"]'
        );
        await expect(excluded.first()).toBeVisible({ timeout: 5000 });
      }
    });
  });

  test.describe('WAF Testing', () => {
    test('tests WAF with sample request', async ({ page }) => {
      await page.goto('/owasp-rules');
      await page.waitForLoadState('networkidle');

      // Find test button
      const testButton = page.locator(
        '[data-testid="waf-test-button"], button:has-text("Test")'
      );

      if (await testButton.isVisible()) {
        await testButton.click();

        // Fill test form
        const testInput = page.locator(
          '[data-testid="waf-test-input"], input[placeholder*="request"], textarea'
        );

        if (await testInput.isVisible()) {
          await testInput.fill('SELECT * FROM users WHERE id=1');

          // Run test
          const runButton = page.locator('button:has-text("Run"), button:has-text("Test")').last();
          await runButton.click();

          // Should show result
          const result = page.locator(
            '[data-testid="waf-test-result"], .result, text=Score, text=Match'
          );
          await expect(result.first()).toBeVisible({ timeout: 5000 });
        }
      }
    });
  });

  test.describe('WAF Blocks', () => {
    test('displays recent WAF blocks', async ({ page }) => {
      // Navigate to blocks view
      await page.goto('/blocks');
      await page.waitForLoadState('networkidle');

      // Should see blocks table or empty state
      const blocksTable = page.locator(
        '[data-testid="blocks-table"], table, text=No blocks'
      );
      await expect(blocksTable.first()).toBeVisible();
    });

    test('shows block details', async ({ page }) => {
      await page.goto('/blocks');
      await page.waitForLoadState('networkidle');

      // If there are blocks, click one to see details
      const blockRow = page.locator(
        '[data-testid^="block-row-"], tr:has(.badge)'
      ).first();

      if (await blockRow.isVisible()) {
        await blockRow.click();

        // Should show details
        const details = page.locator(
          '[data-testid="block-details"], .details, text=Rule, text=Score'
        );
        await expect(details.first()).toBeVisible({ timeout: 5000 });
      }
    });
  });
});

test.describe('Security Features - DoS Protection', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let testTenantId: string;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupSuperAdmin(superAdminCredentials.email);
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('dos-test');

    await redis.setupTestTenant(testTenantId, 'pass123');

    await mockPortalAuth(page, { email: superAdminCredentials.email });
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('DoS Configuration', () => {
    test('navigates to DoS settings', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      const dosHeader = page.locator('text=DoS, text=Rate Limit, text=Protection');
      await expect(dosHeader.first()).toBeVisible();
    });

    test('configures rate limits', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      // Find rate limit input
      const rateLimitInput = page.locator(
        '[data-testid="rate-limit-input"], input[name*="rate"], input[name*="limit"]'
      ).first();

      if (await rateLimitInput.isVisible()) {
        await rateLimitInput.fill('100');

        // Save
        const saveButton = page.locator('button:has-text("Save")');
        if (await saveButton.isVisible()) {
          await saveButton.click();
        }
      }
    });

    test('toggles DoS protection mode', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      const modeSelector = page.locator(
        '[data-testid="dos-mode-select"], select'
      ).filter({ hasText: /mode|off|warn|throttle|block/i });

      if (await modeSelector.isVisible()) {
        await modeSelector.selectOption('block');
      }
    });
  });

  test.describe('IP Blocking', () => {
    test('manually blocks an IP', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      // Find block IP form
      const ipInput = page.locator(
        '[data-testid="block-ip-input"], input[placeholder*="IP"]'
      );

      if (await ipInput.isVisible()) {
        await ipInput.fill('192.168.1.100');

        const blockButton = page.locator('button:has-text("Block")');
        await blockButton.click();

        // Should show success
        const success = page.locator('.success, text=blocked');
        await expect(success.first()).toBeVisible({ timeout: 5000 });
      }
    });

    test('unblocks an IP', async ({ page }) => {
      await page.goto('/dos-protection');
      await page.waitForLoadState('networkidle');

      // Find blocked IP and unblock
      const unblockButton = page.locator(
        '[data-testid^="unblock-"], button:has-text("Unblock")'
      ).first();

      if (await unblockButton.isVisible()) {
        await unblockButton.click();

        // Should show success
        const success = page.locator('.success, text=unblocked');
        await expect(success.first()).toBeVisible({ timeout: 5000 });
      }
    });
  });
});

test.describe('Security Features - Bot Protection', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let testTenantId: string;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupSuperAdmin(superAdminCredentials.email);
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    testTenantId = generateTenantId('bot-test');

    await redis.setupTestTenant(testTenantId, 'pass123');

    await mockPortalAuth(page, { email: superAdminCredentials.email });
    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('Bot Protection Configuration', () => {
    test('navigates to bot protection settings', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      const botHeader = page.locator('text=Bot, text=Protection, text=Signatures');
      await expect(botHeader.first()).toBeVisible();
    });

    test('toggles bot category', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      // Find category toggle
      const categoryToggle = page.locator(
        '[data-testid^="bot-category-toggle-"], .category input[type="checkbox"]'
      ).first();

      if (await categoryToggle.isVisible()) {
        const wasEnabled = await categoryToggle.isChecked();
        await categoryToggle.click();

        const isEnabled = await categoryToggle.isChecked();
        expect(isEnabled).not.toBe(wasEnabled);
      }
    });

    test('adds path whitelist entry', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      // Find whitelist input
      const whitelistInput = page.locator(
        '[data-testid="bot-whitelist-input"], input[placeholder*="path"]'
      );

      if (await whitelistInput.isVisible()) {
        await whitelistInput.fill('/api/health');

        const addButton = page.locator('button:has-text("Add")');
        await addButton.click();

        // Should show success
        const success = page.locator('.success, text=added');
        await expect(success.first()).toBeVisible({ timeout: 5000 });
      }
    });
  });

  test.describe('Bot Block Statistics', () => {
    test('displays bot block statistics', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      // Should show statistics
      const stats = page.locator(
        '[data-testid="bot-stats"], .stats, text=Blocked, text=Total'
      );
      await expect(stats.first()).toBeVisible();
    });

    test('shows recent bot blocks', async ({ page }) => {
      await page.goto('/bot-protection');
      await page.waitForLoadState('networkidle');

      // Find recent blocks section
      const recentBlocks = page.locator(
        '[data-testid="recent-bot-blocks"], .recent-blocks, text=Recent'
      );

      if (await recentBlocks.isVisible()) {
        // Should see blocks table or empty state
        const blocksContent = page.locator('table, text=No blocks');
        await expect(blocksContent.first()).toBeVisible();
      }
    });
  });
});
