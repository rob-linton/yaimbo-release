/**
 * Authentication API Tests for yaimbo-web
 *
 * Tests user login, session management, and authentication endpoints.
 * Uses the existing test customer from .env to avoid modifying production data.
 */

import { test, expect } from '@playwright/test';
import { YaimboApiClient } from '../../../helpers/yaimbo-api.helper';

// Test credentials from .env
const TEST_EMAIL = process.env.TEST_CUSTOMER_EMAIL || 'admin@example.com';
const TEST_PASSWORD = process.env.TEST_CUSTOMER_PASSWORD || 'example-password';

test.describe('yaimbo-web Auth API', () => {
  let api: YaimboApiClient;

  test.beforeAll(async () => {
    api = new YaimboApiClient();
    await api.init();
  });

  test.afterEach(async () => {
    api.clearToken();
  });

  test.afterAll(async () => {
    await api.dispose();
  });

  test.describe('Login', () => {
    test('logs in with valid credentials', async () => {
      const response = await api.login(TEST_EMAIL, TEST_PASSWORD);

      expect(response.token).toBeDefined();
      expect(response.token.length).toBeGreaterThan(20);
    });

    test('rejects invalid password', async () => {
      await expect(api.login(TEST_EMAIL, 'WrongPassword123!')).rejects.toThrow(/401|invalid|credentials/i);
    });

    test('rejects non-existent email', async () => {
      await expect(api.login('nonexistent@test.local', TEST_PASSWORD)).rejects.toThrow(/401|invalid|not found/i);
    });
  });

  test.describe('Authenticated Endpoints', () => {
    test.beforeEach(async () => {
      await api.login(TEST_EMAIL, TEST_PASSWORD);
    });

    test('GET /api/auth/me returns current user', async () => {
      const response = await api.me();

      // API returns {customer: {...}, licenses: [...]} structure
      const meResponse = response as unknown as { customer: { email: string; id: string; email_verified: boolean }; licenses: unknown[] };
      expect(meResponse.customer.email).toBe(TEST_EMAIL);
      expect(meResponse.customer.id).toBeDefined();
    });

    test('rejects unauthenticated request to /me', async () => {
      api.clearToken();
      await expect(api.me()).rejects.toThrow(/401|unauthorized/i);
    });
  });

  test.describe('Instance Authentication', () => {
    // Note: Instance auth tests are skipped because test licenses are already bound to another instance.
    // These tests would require an unbound license which we don't have in the test environment.
    const testInstanceId = 'e2e-test-instance-' + Date.now();

    test.skip('instance login returns token with refresh token', async () => {
      // This test requires an unbound license
      const response = await api.instanceLogin(TEST_EMAIL, TEST_PASSWORD, testInstanceId);

      expect(response.token).toBeDefined();
      // API returns snake_case
      const snakeResponse = response as unknown as { token: string; refresh_token: string };
      expect(snakeResponse.refresh_token).toBeDefined();
    });

    test.skip('instance refresh with valid refresh token', async () => {
      // This test requires an unbound license
      // First login to get refresh token
      const loginResponse = await api.instanceLogin(TEST_EMAIL, TEST_PASSWORD, testInstanceId);
      const snakeLogin = loginResponse as unknown as { refresh_token: string };

      // Clear current token
      api.clearToken();

      // Refresh using refresh token
      const refreshResponse = await api.instanceRefresh(snakeLogin.refresh_token, testInstanceId);

      expect(refreshResponse.token).toBeDefined();
    });
  });

  test.describe('Registration Validation', () => {
    test('rejects weak password', async () => {
      await expect(api.register('newuser@test.local', 'weak')).rejects.toThrow(/400|password/i);
    });

    test('rejects invalid email format', async () => {
      await expect(api.register('not-an-email', 'StrongPassword123!')).rejects.toThrow(/400|email|invalid/i);
    });

    test('rejects duplicate email registration', async () => {
      // Try to register with existing email
      await expect(api.register(TEST_EMAIL, 'StrongPassword123!')).rejects.toThrow(/409|already|exists|duplicate/i);
    });
  });

  test.describe('Email Verification', () => {
    test('rejects invalid verification token', async () => {
      await expect(api.verifyEmail('invalid-token-12345')).rejects.toThrow(/400|404|invalid|token/i);
    });

    test('checks verification status for verified user', async () => {
      const response = await api.checkVerification(TEST_EMAIL);
      expect(response.verified).toBe(true);
    });
  });
});
