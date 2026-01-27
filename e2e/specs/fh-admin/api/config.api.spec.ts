import { test, expect, uniqueTestId } from '../../../fixtures/api.fixture';
import { defaultTestTenant } from '../../../fixtures/test-data';

/**
 * Config API Tests
 *
 * Tests configuration endpoints including:
 * - Global defaults
 * - Global DoS defaults
 * - Quota presets
 * - Per-tenant config
 * - Per-tenant quota
 * - Per-tenant metadata
 */

test.describe('Config API', () => {
  test.describe('Global Defaults (Super-Admin Only)', () => {
    test('GET /api/config/defaults - super admin can get global defaults', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const defaults = await superAdminApi.getGlobalDefaults();

      expect(defaults).toBeDefined();
      expect(typeof defaults).toBe('object');
    });

    test('GET /api/config/defaults - tenant cannot get global defaults', async ({ tenantApi }) => {
      await expect(tenantApi.getGlobalDefaults()).rejects.toMatchObject({
        status: 403,
      });
    });

    test('PUT /api/config/defaults - super admin can update global defaults', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get current values first
      const original = await superAdminApi.getGlobalDefaults();

      // Update with a test value (Redis stores as strings)
      await superAdminApi.updateGlobalDefaults({
        max_body_size: '20971520', // 20MB
      });

      // Verify the update (values are strings from Redis)
      const updated = await superAdminApi.getGlobalDefaults();
      expect(updated.max_body_size).toBe('20971520');

      // Restore original
      await superAdminApi.updateGlobalDefaults(original);
    });

    test('PUT /api/config/defaults - tenant cannot update global defaults', async ({
      tenantApi,
    }) => {
      await expect(tenantApi.updateGlobalDefaults({ max_body_size: 1000 })).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('Global DoS Defaults (Super-Admin Only)', () => {
    test('GET /api/config/dos-defaults - super admin can get global DoS defaults', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const defaults = await superAdminApi.getGlobalDosDefaults();

      expect(defaults).toBeDefined();
      expect(typeof defaults).toBe('object');
    });

    test('GET /api/config/dos-defaults - tenant cannot get global DoS defaults', async ({
      tenantApi,
    }) => {
      await expect(tenantApi.getGlobalDosDefaults()).rejects.toMatchObject({
        status: 403,
      });
    });

    test('PUT /api/config/dos-defaults - super admin can update global DoS defaults', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get current values first
      const original = await superAdminApi.getGlobalDosDefaults();

      // Update with a test value (Redis stores as strings)
      await superAdminApi.updateGlobalDosDefaults({
        ip_burst_limit: 150,
      });

      // Verify the update (values are strings from Redis)
      const updated = await superAdminApi.getGlobalDosDefaults();
      expect(updated.ip_burst_limit).toBe('150');

      // Restore original
      await superAdminApi.updateGlobalDosDefaults(original);
    });
  });

  test.describe('Quota Presets (Agency Tier Only)', () => {
    // NOTE: Quota presets are only manageable on Agency tier
    // These tests will handle both Agency and non-Agency responses

    test('GET /api/config/quota-presets - super admin can get quota presets', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      try {
        const presets = await superAdminApi.getQuotaPresets();
        expect(presets).toBeDefined();
        expect(typeof presets).toBe('object');
      } catch (error) {
        // Non-agency tier returns 403
        expect((error as { status: number }).status).toBe(403);
      }
    });

    test('GET /api/config/quota-presets - tenant cannot get quota presets', async ({
      tenantApi,
    }) => {
      await expect(tenantApi.getQuotaPresets()).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('Tenant Config', () => {
    test('GET /api/tenants/:id/config - super admin can get tenant config', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const config = await superAdminApi.getTenantConfig(defaultTestTenant.id);

      expect(config).toBeDefined();
      expect(typeof config).toBe('object');
    });

    test('GET /api/tenants/:id/config - tenant can get own config', async ({ tenantApi }) => {
      const config = await tenantApi.getTenantConfig(defaultTestTenant.id);

      expect(config).toBeDefined();
      expect(typeof config).toBe('object');
    });

    test('GET /api/tenants/:id/config - tenant cannot get other tenant config', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const otherTenantId = uniqueTestId('other');
      await superAdminApi.createTenant({
        id: otherTenantId,
        password: 'Password123456!',
      });

      await expect(tenantApi.getTenantConfig(otherTenantId)).rejects.toMatchObject({
        status: 403,
      });

      await redis.cleanupTenant(otherTenantId);
    });

    test('PUT /api/tenants/:id/config - super admin can update tenant config', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get current values first
      const original = await superAdminApi.getTenantConfig(defaultTestTenant.id);

      // Update with a test value (Redis stores as strings)
      await superAdminApi.updateTenantConfig(defaultTestTenant.id, {
        max_body_size: '15728640', // 15MB
      });

      // Verify the update (values are strings from Redis)
      const updated = await superAdminApi.getTenantConfig(defaultTestTenant.id);
      expect(updated.max_body_size).toBe('15728640');

      // Restore original (clear custom value)
      await superAdminApi.updateTenantConfig(defaultTestTenant.id, original);
    });

    test('PUT /api/tenants/:id/config - tenant can update own config', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get original first
      const original = await tenantApi.getTenantConfig(defaultTestTenant.id);

      // Update (Redis stores as strings)
      await tenantApi.updateTenantConfig(defaultTestTenant.id, {
        max_retries: '3',
      });

      // Verify (values are strings from Redis)
      const updated = await tenantApi.getTenantConfig(defaultTestTenant.id);
      expect(updated.max_retries).toBe('3');

      // Restore
      await superAdminApi.updateTenantConfig(defaultTestTenant.id, original);
    });
  });

  test.describe('Tenant Quota (Agency Tier Only)', () => {
    // NOTE: Per-tenant quota management is only available for Agency tier
    // Non-agency tiers get 403

    test('GET /api/tenants/:id/quota - super admin can get tenant quota', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      try {
        const quota = await superAdminApi.getTenantQuota(defaultTestTenant.id);
        expect(quota).toBeDefined();
        expect(quota).toHaveProperty('max_routes');
        expect(quota).toHaveProperty('max_domains');
      } catch (error) {
        // Non-agency tier returns 403
        expect((error as { status: number }).status).toBe(403);
      }
    });

    test('GET /api/tenants/:id/quota - tenant cannot get quota', async ({ tenantApi }) => {
      await expect(tenantApi.getTenantQuota(defaultTestTenant.id)).rejects.toMatchObject({
        status: 403,
      });
    });

    test('PUT /api/tenants/:id/quota - super admin can update tenant quota (Agency tier)', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      try {
        // Get original first
        const original = await superAdminApi.getTenantQuota(defaultTestTenant.id);

        // Update
        await superAdminApi.updateTenantQuota(defaultTestTenant.id, {
          max_routes: 50,
        });

        // Verify
        const updated = await superAdminApi.getTenantQuota(defaultTestTenant.id);
        expect(updated.max_routes).toBe(50);

        // Restore
        await superAdminApi.updateTenantQuota(defaultTestTenant.id, original);
      } catch (error) {
        // Non-agency tier returns 403
        expect((error as { status: number }).status).toBe(403);
      }
    });
  });

  test.describe('Tenant Metadata', () => {
    test('GET /api/tenants/:id/metadata - super admin can get tenant metadata', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const metadata = await superAdminApi.getTenantMetadata(defaultTestTenant.id);

      expect(metadata).toBeDefined();
      expect(typeof metadata).toBe('object');
    });

    test('GET /api/tenants/:id/metadata - tenant can get own metadata', async ({ tenantApi }) => {
      const metadata = await tenantApi.getTenantMetadata(defaultTestTenant.id);

      expect(metadata).toBeDefined();
      expect(typeof metadata).toBe('object');
    });

    test('PUT /api/tenants/:id/metadata - super admin can update tenant metadata', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get original
      const original = await superAdminApi.getTenantMetadata(defaultTestTenant.id);

      // Update
      await superAdminApi.updateTenantMetadata(defaultTestTenant.id, {
        ...original,
        test_field: 'test_value',
      });

      // Verify
      const updated = await superAdminApi.getTenantMetadata(defaultTestTenant.id);
      expect(updated.test_field).toBe('test_value');

      // Cleanup - remove test field
      delete (original as Record<string, unknown>).test_field;
      await superAdminApi.updateTenantMetadata(defaultTestTenant.id, original);
    });

    test('PUT /api/tenants/:id/metadata - tenant can update own metadata', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Get original
      const original = await tenantApi.getTenantMetadata(defaultTestTenant.id);

      // Update
      await tenantApi.updateTenantMetadata(defaultTestTenant.id, {
        ...original,
        tenant_custom_field: 'tenant_custom_value',
      });

      // Verify
      const updated = await tenantApi.getTenantMetadata(defaultTestTenant.id);
      expect(updated.tenant_custom_field).toBe('tenant_custom_value');

      // Cleanup
      await superAdminApi.updateTenantMetadata(defaultTestTenant.id, original);
    });

    test('PUT /api/tenants/:id/metadata - tenant cannot update other tenant metadata', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const otherTenantId = uniqueTestId('other');
      await superAdminApi.createTenant({
        id: otherTenantId,
        password: 'Password123456!',
      });

      await expect(
        tenantApi.updateTenantMetadata(otherTenantId, { hacked: 'true' })
      ).rejects.toMatchObject({
        status: 403,
      });

      await redis.cleanupTenant(otherTenantId);
    });
  });
});
