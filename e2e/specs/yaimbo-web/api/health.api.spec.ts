/**
 * Health & Status API Tests for yaimbo-web
 *
 * Tests the public health check endpoints that verify service availability.
 */

import { test, expect } from '@playwright/test';
import { YaimboApiClient } from '../../../helpers/yaimbo-api.helper';

test.describe('yaimbo-web Health API', () => {
  let api: YaimboApiClient;

  test.beforeAll(async () => {
    api = new YaimboApiClient();
    await api.init();
  });

  test.afterAll(async () => {
    await api.dispose();
  });

  test('GET /health returns ok', async () => {
    const response = await api.health();
    expect(response).toBe('ok');
  });

  test('GET /api/status returns status with version', async () => {
    const status = await api.status();

    expect(status.status).toBe('ok');
    expect(status.version).toBeDefined();
    expect(status.version).toMatch(/^\d+\.\d+\.\d+/); // semver format
    // Note: yaimbo-web returns 'service' and 'timestamp', not 'database'
  });

  test('GET /api/version returns latest version info', async () => {
    const version = await api.getVersion();

    expect(version.version).toBeDefined();
    expect(version.version).toMatch(/^\d+\.\d+\.\d+/);
    // Optional fields may or may not be present
    if (version.releaseNotesUrl) {
      expect(version.releaseNotesUrl).toContain('http');
    }
    if (version.dockerImage) {
      expect(version.dockerImage).toContain('yaimbo');
    }
  });

  test('GET /api/public-key returns Ed25519 public key', async () => {
    const result = await api.getPublicKey();

    // API returns snake_case 'public_key' not camelCase
    const publicKey = (result as unknown as { public_key: string }).public_key;
    expect(publicKey).toBeDefined();
    // Ed25519 public keys are 32 bytes, base64 encoded = 44 chars
    expect(publicKey.length).toBeGreaterThan(40);
  });
});
