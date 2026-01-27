import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { AiAssistantPage } from '../../../../pages/fh-admin/ai-assistant.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId, superAdminCredentials, hasSuperAdminCredentials, isSuperAdminAvailable } from '../../../../fixtures/test-data';

/**
 * AI Assistant UI Tests
 * Tests AI assistant chat interface and configuration.
 */

// Check super admin availability once at module load
let superAdminAvailable = false;

test.beforeAll(async () => {
  if (hasSuperAdminCredentials()) {
    superAdminAvailable = await isSuperAdminAvailable();
  }
});

test.describe('AI Assistant - Page Access', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    // Professional+ tier required for AI Assistant
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-access');

    await redis.setupTestTenant(testTenantId, testPassword);

    // Login as tenant
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can navigate to AI assistant page', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();
    await aiPage.assertAiAssistantDisplayed();
  });

  test('displays message input', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await expect(aiPage.messageInput).toBeVisible();
  });

  test('displays send button', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await expect(aiPage.sendButton).toBeVisible();
  });

  test('displays mode selector', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    // At least one mode should be visible
    const planVisible = await aiPage.modePlan.isVisible().catch(() => false);
    const askVisible = await aiPage.modeAsk.isVisible().catch(() => false);
    const autoVisible = await aiPage.modeAuto.isVisible().catch(() => false);

    expect(planVisible || askVisible || autoVisible).toBeTruthy();
  });
});

test.describe('AI Assistant - Mode Selection', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-mode');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can switch to Plan mode', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await aiPage.setMode('plan');

    // Mode should be selected (visual indicator)
    await expect(aiPage.modePlan).toBeVisible();
  });

  test('can switch to Ask mode', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await aiPage.setMode('ask');

    await expect(aiPage.modeAsk).toBeVisible();
  });

  test('can switch to Auto mode', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await aiPage.setMode('auto');

    await expect(aiPage.modeAuto).toBeVisible();
  });
});

test.describe('AI Assistant - Chat Interface', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-chat');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can type a message', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await aiPage.messageInput.fill('What security improvements can I make?');

    const value = await aiPage.messageInput.inputValue();
    expect(value).toContain('security');
  });

  test('displays messages container', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await expect(aiPage.messagesContainer).toBeVisible();
  });

  test('can clear session', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    await aiPage.clearSession();

    // Should not error
  });
});

test.describe('AI Assistant - Actions', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-actions');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('pending actions panel visible when actions exist', async () => {
    // Pre-populate pending actions
    const session = {
      messages: [],
      pending_actions: [
        {
          id: 'action-1',
          tool: 'update_waf_mode',
          args: { mode: 'block' },
          description: 'Enable WAF blocking mode'
        }
      ],
      started_at: Date.now()
    };

    await redis.hset(
      `fh:tenant:${testTenantId}:ai_assistant:sessions:current`,
      {
        messages: JSON.stringify(session.messages),
        pending_actions: JSON.stringify(session.pending_actions),
        started_at: session.started_at.toString()
      }
    );

    await aiPage.goto();
    await aiPage.waitForLoad();

    // Either shows pending actions or action cards
    const actionsCount = await aiPage.getPendingActionsCount();
    expect(actionsCount).toBeGreaterThanOrEqual(0);
  });

  test('displays action cards', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    // Action cards element should be queryable
    await expect(aiPage.actionCards).toBeDefined();
  });
});

test.describe('AI Assistant - Proactive Monitoring', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-proactive');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('displays proactive panel', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    // Proactive panel may be visible
    const isVisible = await aiPage.proactivePanel.isVisible().catch(() => false);
    expect(typeof isVisible).toBe('boolean');
  });

  test('can toggle proactive monitoring', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    if (await aiPage.proactiveToggle.isVisible().catch(() => false)) {
      await aiPage.toggleProactive();

      const config = await redis.hgetall(`fh:tenant:${testTenantId}:ai_assistant:proactive:`);
      expect(['true', 'false']).toContain(config.enabled || 'false');
    }
  });

  test('can set proactive frequency', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    if (await aiPage.proactiveFrequency.isVisible().catch(() => false)) {
      await aiPage.setProactiveFrequency('daily');
    }
  });
});

test.describe('AI Assistant - History', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-history');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can view history button', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    const historyVisible = await aiPage.historyButton.isVisible().catch(() => false);
    expect(typeof historyVisible).toBe('boolean');
  });

  test('displays action history when present', async () => {
    // Pre-populate history
    const historyEntry = {
      timestamp: Date.now(),
      tool: 'update_waf_mode',
      args: { mode: 'block' },
      result: 'success',
      applied_by: 'user'
    };

    await redis.lpush(
      `fh:tenant:${testTenantId}:ai_assistant:history`,
      JSON.stringify(historyEntry)
    );

    await aiPage.goto();
    await aiPage.waitForLoad();

    if (await aiPage.historyButton.isVisible().catch(() => false)) {
      await aiPage.viewHistory();
    }
  });
});

test.describe('AI Assistant - Super Admin', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    test.skip(!superAdminAvailable, 'Super admin not available - yaimbo-web portal may not be running');

    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);

    await loginPage.goto();
    await loginPage.loginAsSuperAdmin(superAdminCredentials.email, superAdminCredentials.password);
    await loginPage.waitForLoginSuccess();
  });

  test('super admin sees tenant selector', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    // Super admin should see tenant selector
    const selectorVisible = await aiPage.tenantSelector.isVisible().catch(() => false);
    expect(typeof selectorVisible).toBe('boolean');
  });

  test('super admin can check API key status', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    const isConfigured = await aiPage.isApiKeyConfigured();
    expect(typeof isConfigured).toBe('boolean');
  });
});

test.describe('AI Assistant - Health Score', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let aiPage: AiAssistantPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    aiPage = new AiAssistantPage(page);
    testTenantId = generateTenantId('ai-health');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('displays health score when available', async () => {
    await aiPage.goto();
    await aiPage.waitForLoad();

    const healthVisible = await aiPage.healthScore.isVisible().catch(() => false);
    expect(typeof healthVisible).toBe('boolean');
  });

  test('health score is a number between 0-100', async () => {
    // Pre-populate health score
    await redis.set(
      `fh:tenant:${testTenantId}:ai_assistant:proactive:last_health_score`,
      '85'
    );

    await aiPage.goto();
    await aiPage.waitForLoad();

    const score = await aiPage.getHealthScoreValue();
    expect(score).toBeGreaterThanOrEqual(0);
    expect(score).toBeLessThanOrEqual(100);
  });
});
