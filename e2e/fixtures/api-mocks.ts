import { Page, Route } from '@playwright/test';

/**
 * API mocking utilities for external service dependencies.
 * These mocks allow testing flows that depend on external services
 * like yaimbo-web portal, DNS verification, and ACME certificates.
 */

/**
 * Mock yaimbo-web portal authentication (for setup wizard)
 */
export async function mockPortalAuth(page: Page, options?: {
  email?: string;
  verified?: boolean;
  tier?: string;
}): Promise<void> {
  const email = options?.email || 'test@example.com';
  const verified = options?.verified ?? true;
  const tier = options?.tier || 'professional';

  // Mock portal login (setup wizard)
  await page.route('**/api/setup/login', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        success: true,
        email,
        token: 'mock-portal-token',
        customer_id: 'cust_test123',
        license: {
          status: 'active',
          tier,
          max_domains: 10,
          max_tenants: 5,
        },
      }),
    });
  });

  // Mock portal registration
  await page.route('**/api/setup/register', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        success: true,
        email,
        requires_verification: !verified,
      }),
    });
  });

  // Mock email verification check
  await page.route('**/api/setup/check-verification', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        verified,
        email: verified ? email : undefined,
      }),
    });
  });

  // Mock resend verification
  await page.route('**/api/setup/resend-verification', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ success: true }),
    });
  });
}

/**
 * Mock super admin authentication via /api/auth/login
 * This is separate from portal auth because the login endpoint
 * validates against the linked yaimbo-web account.
 */
export async function mockSuperAdminAuth(page: Page, options?: {
  email?: string;
  tier?: string;
  shouldFail?: boolean;
  errorMessage?: string;
}): Promise<void> {
  const email = options?.email || 'admin@example.com';
  const tier = options?.tier || 'professional';
  const shouldFail = options?.shouldFail ?? false;
  const errorMessage = options?.errorMessage || 'Invalid credentials';

  // Mock login endpoint
  await page.route('**/api/auth/login', async (route: Route) => {
    const request = route.request();
    const postData = request.postDataJSON();

    // Check if this is a super admin login (has email field)
    if (postData?.email) {
      if (shouldFail) {
        await route.fulfill({
          status: 401,
          contentType: 'application/json',
          body: JSON.stringify({ error: errorMessage }),
        });
      } else {
        await route.fulfill({
          status: 200,
          contentType: 'application/json',
          body: JSON.stringify({
            success: true,
            token: 'mock-admin-jwt-token',
            session_type: 'super_admin',
            email,
            license: {
              status: 'active',
              tier,
              max_domains: 10,
              max_tenants: 5,
            },
          }),
        });
      }
    } else {
      // Not a super admin login, continue with the request
      await route.continue();
    }
  });

  // Mock session validation endpoint
  await page.route('**/api/auth/session', async (route: Route) => {
    if (shouldFail) {
      await route.fulfill({
        status: 401,
        contentType: 'application/json',
        body: JSON.stringify({ error: 'Not authenticated' }),
      });
    } else {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          valid: true,
          session_type: 'super_admin',
          email,
          license: {
            status: 'active',
            tier,
            max_domains: 10,
            max_tenants: 5,
          },
        }),
      });
    }
  });
}

/**
 * Mock DNS verification
 */
export async function mockDnsCheck(page: Page, options?: {
  configured?: boolean;
  serverIp?: string;
}): Promise<void> {
  const configured = options?.configured ?? true;
  const serverIp = options?.serverIp || '192.168.1.1';

  // Mock server IP lookup
  await page.route('**/api/setup/server-ip', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        ip: serverIp,
      }),
    });
  });

  await page.route('**/api/dns/server-ip', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        ip: serverIp,
      }),
    });
  });

  // Mock DNS check
  await page.route('**/api/setup/dns-check', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        dns_configured: configured,
        resolved_ips: configured ? [serverIp] : [],
        expected_ip: serverIp,
      }),
    });
  });

  // Mock domain DNS check
  await page.route('**/api/domains/*/dns/check', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        dns_configured: configured,
        resolved_ips: configured ? [serverIp] : [],
      }),
    });
  });
}

/**
 * Mock ACME certificate operations
 */
export async function mockAcmeCert(page: Page, options?: {
  status?: 'pending' | 'active' | 'error';
  errorMessage?: string;
}): Promise<void> {
  const status = options?.status || 'active';
  const errorMessage = options?.errorMessage;

  // Mock TLS request
  await page.route('**/api/setup/tls', async (route: Route) => {
    if (status === 'error') {
      await route.fulfill({
        status: 500,
        contentType: 'application/json',
        body: JSON.stringify({
          error: errorMessage || 'Certificate request failed',
        }),
      });
    } else {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          status: status === 'active' ? 'active' : 'pending',
        }),
      });
    }
  });

  // Mock TLS status polling
  await page.route('**/api/setup/tls/status*', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        status,
        expires_at: status === 'active' ? Date.now() + 90 * 24 * 60 * 60 * 1000 : undefined,
        error: status === 'error' ? errorMessage : undefined,
      }),
    });
  });

  // Mock domain TLS operations
  await page.route('**/api/domains/*/tls', async (route: Route) => {
    const method = route.request().method();
    if (method === 'GET') {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          mode: status === 'active' ? 'acme' : 'off',
          status,
        }),
      });
    } else {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({ updated: true }),
      });
    }
  });

  await page.route('**/api/domains/*/tls/acme', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        status: 'pending',
        message: 'Certificate request initiated',
      }),
    });
  });

  await page.route('**/api/domains/*/tls/status', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ status }),
    });
  });
}

/**
 * Mock domain verification
 */
export async function mockDomainVerification(page: Page, options?: {
  verified?: boolean;
  token?: string;
}): Promise<void> {
  const verified = options?.verified ?? true;
  const token = options?.token || 'yaimbo-verify-abc123';

  // Mock verification initiation
  await page.route('**/api/domains/*/verify', async (route: Route) => {
    const method = route.request().method();
    if (method === 'POST') {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          token,
          instructions: `Add CNAME record: _yaimbo-verify -> ${token}`,
        }),
      });
    } else {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          verified,
          token: verified ? undefined : token,
        }),
      });
    }
  });

  // Mock verification status
  await page.route('**/api/domains/*/verify/status', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        verified,
        verified_at: verified ? Date.now() : undefined,
      }),
    });
  });
}

/**
 * Mock AI Assistant API
 */
export async function mockAiAssistant(page: Page, options?: {
  response?: string;
  actions?: Array<{ id: string; type: string; [key: string]: unknown }>;
}): Promise<void> {
  const response = options?.response || 'Based on your current WAF configuration, I recommend enabling additional rules for SQL injection protection.';
  const actions = options?.actions || [
    { id: 'action-1', type: 'enable_rule', rule_id: '942100', description: 'Enable SQL Injection rule' },
  ];

  await page.route('**/api/tenants/*/ai-assistant/analyze', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        response,
        pending_actions: actions,
        session_id: 'session-test-123',
      }),
    });
  });

  await page.route('**/api/tenants/*/ai-assistant/apply', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        applied: true,
        results: actions.map(a => ({ action_id: a.id, success: true })),
      }),
    });
  });

  await page.route('**/api/tenants/*/ai-assistant/context', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        waf_enabled: true,
        paranoia_level: 1,
        mode: 'block',
      }),
    });
  });
}

/**
 * Mock license operations
 */
export async function mockLicense(page: Page, options?: {
  status?: 'active' | 'expired' | 'unlicensed';
  tier?: string;
  maxDomains?: number;
  maxTenants?: number;
}): Promise<void> {
  const status = options?.status || 'active';
  const tier = options?.tier || 'professional';
  const maxDomains = options?.maxDomains || 10;
  const maxTenants = options?.maxTenants || 5;

  await page.route('**/api/admin/license', async (route: Route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        status,
        tier,
        max_domains: maxDomains,
        max_tenants: maxTenants,
        expires_at: status === 'active' ? Date.now() + 365 * 24 * 60 * 60 * 1000 : undefined,
      }),
    });
  });
}

/**
 * Mock the external yaimbo-web portal API (portal.yaimbo.example.com)
 * This is required for super admin authentication which calls the portal directly.
 */
export async function mockYaimboPortal(page: Page, options?: {
  email?: string;
  customerId?: string;
  tier?: string;
}): Promise<void> {
  const email = options?.email || 'admin@example.com';
  const customerId = options?.customerId || 'cust_test123';
  const tier = options?.tier || 'professional';

  // Mock the portal instance-login endpoint (called by fh-admin backend)
  // Note: This won't work because the backend makes the HTTP call, not the browser
  // We need a different approach - see below
}

/**
 * Setup Redis with super admin authentication data
 * Since super admin login calls the portal from the backend (not browser),
 * we can't intercept those calls with Playwright. Instead, we setup Redis
 * with the necessary account data so the super admin login works.
 */
export async function setupSuperAdminAuth(redisHelper: any, options?: {
  email?: string;
  customerId?: string;
  tier?: string;
}): Promise<void> {
  const email = options?.email || 'admin@example.com';
  const customerId = options?.customerId || 'cust_test123';
  const tier = options?.tier || 'professional';

  // Set up the account link in Redis (simulates a linked yaimbo account)
  await redisHelper.redis.set('fh:account:email', email);
  await redisHelper.redis.set('fh:account:customer_id', customerId);
  await redisHelper.redis.set('fh:account:token', 'mock-portal-token-for-testing');
  await redisHelper.redis.set('fh:account:token_expires_at', (Date.now() + 24 * 60 * 60 * 1000).toString());

  // Add to access list
  await redisHelper.redis.sadd('fh:access:users', customerId);
  await redisHelper.redis.hset(`fh:access:user:${customerId}`, {
    email: email,
    added_at: Date.now().toString(),
    added_by: 'e2e_setup',
  });

  // Setup license
  await redisHelper.redis.set('fh:license:status', 'active');
  await redisHelper.redis.set('fh:license:tier', tier);
  await redisHelper.redis.set('fh:license:max_tenants', '10');
  await redisHelper.redis.set('fh:license:max_domains', '50');
  await redisHelper.redis.set('fh:license:api_access', 'true');
  await redisHelper.redis.set('fh:license:expires_at', (Date.now() + 365 * 24 * 60 * 60 * 1000).toString());
}

/**
 * Apply all standard mocks for external services
 */
export async function mockAllExternalServices(page: Page): Promise<void> {
  await mockPortalAuth(page);
  await mockDnsCheck(page);
  await mockAcmeCert(page);
  await mockDomainVerification(page);
  await mockAiAssistant(page);
  await mockLicense(page);
}
