/**
 * License API Tests for yaimbo-web
 *
 * Tests license listing, status checking, activation, and release.
 * Uses the existing test customer from .env to avoid modifying production data.
 */

import { test, expect } from '@playwright/test';
import { YaimboApiClient } from '../../../helpers/yaimbo-api.helper';

// Test credentials from .env
const TEST_EMAIL = process.env.TEST_CUSTOMER_EMAIL || 'admin@example.com';
const TEST_PASSWORD = process.env.TEST_CUSTOMER_PASSWORD || 'example-password';

// Interface for snake_case API responses
interface SnakeLicense {
  id?: string;
  license_id?: string;
  license_key?: string;
  customer_id?: string;
  tier?: string;
  max_domains?: number;
  max_tenants?: number;
  api_access?: boolean;
  issued_at?: string;
  expires_at?: string;
  status?: string;
  bound_instance_id?: string | null;
  bound_at?: string | null;
  is_bound?: boolean;
  days_until_expiry?: number;
}

// Interface for license lookup response
interface LicenseLookupResponse {
  count: number;
  licenses: SnakeLicense[];
}

test.describe('yaimbo-web License API', () => {
  let api: YaimboApiClient;
  let testLicenseId: string;

  test.beforeAll(async () => {
    api = new YaimboApiClient();
    await api.init();

    // Login to get a token
    await api.login(TEST_EMAIL, TEST_PASSWORD);

    // Get the first license for this customer
    const response = await api.lookupLicenses();
    // API returns {count: N, licenses: [...]} structure
    const lookupResponse = response as unknown as LicenseLookupResponse;
    if (lookupResponse.licenses && lookupResponse.licenses.length > 0) {
      testLicenseId = lookupResponse.licenses[0].id || lookupResponse.licenses[0].license_id || '';
    }
  });

  test.afterAll(async () => {
    await api.dispose();
  });

  test.describe('License Lookup', () => {
    test('lists licenses for authenticated customer', async () => {
      const response = await api.lookupLicenses();
      // API returns {count: N, licenses: [...]} structure
      const lookupResponse = response as unknown as LicenseLookupResponse;

      expect(lookupResponse.licenses).toBeInstanceOf(Array);
      expect(lookupResponse.licenses.length).toBeGreaterThan(0);
      expect(lookupResponse.count).toBe(lookupResponse.licenses.length);
      // Check that we have valid license data
      expect(lookupResponse.licenses[0].id || lookupResponse.licenses[0].license_id).toBeDefined();
    });

    test('rejects unauthenticated lookup', async () => {
      api.clearToken();
      await expect(api.lookupLicenses()).rejects.toThrow(/401|unauthorized/i);

      // Re-login for subsequent tests
      await api.login(TEST_EMAIL, TEST_PASSWORD);
    });
  });

  test.describe('License Status', () => {
    test('gets status for license', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      const status = await api.getLicenseStatus(testLicenseId);
      const snakeStatus = status as unknown as SnakeLicense;

      expect(snakeStatus.status).toBeDefined();
      expect(snakeStatus.expires_at).toBeDefined();
    });

    test('rejects status check for non-existent license', async () => {
      await expect(api.getLicenseStatus('00000000-0000-0000-0000-000000000000')).rejects.toThrow(/404|not found/i);
    });
  });

  test.describe('License Activation', () => {
    const testInstanceId = `e2e-test-instance-${Date.now()}`;

    test.afterEach(async () => {
      // Always try to release the license after activation tests
      if (testLicenseId) {
        try {
          await api.releaseLicense(testLicenseId);
        } catch {
          // Ignore if already released
        }
      }
    });

    test('activates unbound license', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // First ensure it's released
      try {
        await api.releaseLicense(testLicenseId);
      } catch {
        // Ignore - may already be unbound
      }

      const license = await api.activateLicense(testLicenseId, testInstanceId);
      const snakeLicense = license as unknown as SnakeLicense;

      // API returns license_id and bound_at (not bound_instance_id)
      expect(snakeLicense.license_id).toBe(testLicenseId);
      expect(snakeLicense.bound_at).toBeDefined();
    });

    test('rejects activation of already-bound license to different instance', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // First activate to instance A
      try {
        await api.releaseLicense(testLicenseId);
      } catch {
        // Ignore
      }
      await api.activateLicense(testLicenseId, testInstanceId);

      // Try to activate to instance B - should fail
      await expect(api.activateLicense(testLicenseId, 'different-instance')).rejects.toThrow(/409|already bound|conflict/i);
    });

    test('allows re-activation to same instance', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // First activate
      try {
        await api.releaseLicense(testLicenseId);
      } catch {
        // Ignore - may already be unbound
      }
      await api.activateLicense(testLicenseId, testInstanceId);

      // Re-activate to same instance should work
      const license = await api.activateLicense(testLicenseId, testInstanceId);
      const snakeLicense = license as unknown as SnakeLicense;
      // API returns license_id and bound_at
      expect(snakeLicense.license_id).toBe(testLicenseId);
      expect(snakeLicense.bound_at).toBeDefined();
    });
  });

  test.describe('License Release', () => {
    const testInstanceId = `e2e-test-instance-${Date.now()}`;

    test('releases bound license', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // First bind the license
      try {
        await api.releaseLicense(testLicenseId);
      } catch {
        // Ignore - may already be unbound
      }
      await api.activateLicense(testLicenseId, testInstanceId);

      // Now release
      const response = await api.releaseLicense(testLicenseId);
      // API returns {success: true, message: "..."}
      const releaseResponse = response as unknown as { success: boolean; message: string };

      expect(releaseResponse.success).toBe(true);
    });

    test('release fails for already unbound license', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // Ensure released first
      try {
        await api.releaseLicense(testLicenseId);
      } catch {
        // Ignore - may already be unbound
      }

      // Release again should fail with 400
      await expect(api.releaseLicense(testLicenseId)).rejects.toThrow(/400|not_bound/i);
    });
  });

  test.describe('License Download', () => {
    test('downloads license key', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      const license = await api.downloadLicense(testLicenseId);
      const snakeLicense = license as unknown as SnakeLicense;

      expect(snakeLicense.license_id || snakeLicense.id).toBe(testLicenseId);
      expect(snakeLicense.license_key).toBeDefined();
      expect(snakeLicense.license_key!.length).toBeGreaterThan(50);
    });
  });

  test.describe('License Verification (Public)', () => {
    test('verifies valid license key', async () => {
      test.skip(!testLicenseId, 'No license found for test customer');

      // Get the license key
      const license = await api.downloadLicense(testLicenseId);
      const snakeLicense = license as unknown as SnakeLicense;

      // Verify it (public endpoint works without auth after we clear token)
      api.clearToken();
      const status = await api.verifyLicense(snakeLicense.license_key!);

      expect(status.valid).toBe(true);

      // Re-login for cleanup
      await api.login(TEST_EMAIL, TEST_PASSWORD);
    });

    test('rejects invalid license key', async () => {
      api.clearToken();
      // API returns {valid: false, ...} with 200 status for invalid keys
      const status = await api.verifyLicense('invalid-license-key');
      expect(status.valid).toBe(false);

      // Re-login for cleanup
      await api.login(TEST_EMAIL, TEST_PASSWORD);
    });
  });
});
