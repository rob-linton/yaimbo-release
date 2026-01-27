import { test, expect, uniqueTestId } from '../../../fixtures/api.fixture';
import { defaultTestTenant, superAdminCredentials } from '../../../fixtures/test-data';

/**
 * Tenants API Tests
 *
 * Tests tenant management endpoints including:
 * - Tenant CRUD operations
 * - Tenant status management
 * - Tenant password management
 * - Tenant profile management
 * - Tenant invitations
 * - Tenant audit log
 */

test.describe('Tenants API', () => {
  test.describe('Tenant List', () => {
    test('GET /api/tenants - super admin can list all tenants', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenants = await superAdminApi.listTenants();

      expect(Array.isArray(tenants)).toBe(true);
      // Returns array of tenant IDs, should include the default test tenant
      expect(tenants).toContain(defaultTestTenant.id);
    });

    test('GET /api/tenants - tenant user can list tenants they have access to', async ({ tenantApi }) => {
      // Tenant users can list tenants - they get only tenants they have access to
      const tenants = await tenantApi.listTenants();
      expect(Array.isArray(tenants)).toBe(true);
      // Should contain their own tenant
      expect(tenants).toContain(defaultTestTenant.id);
    });
  });

  test.describe('Tenant CRUD', () => {
    test('POST /api/tenants - super admin can create tenant', async ({ superAdminApi, redis }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('create');
      const response = await superAdminApi.createTenant({
        id: tenantId,
        password: 'NewTenant1234',
        metadata: {
          company_name: 'Test Corp',
          contact_email: 'test@testcorp.com',
        },
      });

      // Create returns {id, created: true}
      expect(response.id).toBe(tenantId);

      // Verify tenant was created by fetching it
      const tenant = await superAdminApi.getTenant(tenantId);
      expect(tenant.enabled).toBe(true);
      expect(tenant.status).toBe('active');

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('POST /api/tenants - tenant ID must be unique', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Try to create with an existing tenant ID
      await expect(
        superAdminApi.createTenant({
          id: defaultTestTenant.id,
          password: 'Password1234',
        })
      ).rejects.toMatchObject({
        status: 409, // Conflict
      });
    });

    test('POST /api/tenants - tenant ID must be DNS-compatible', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Invalid tenant IDs
      await expect(
        superAdminApi.createTenant({
          id: 'UPPERCASE-ID',
          password: 'Password1234',
        })
      ).rejects.toMatchObject({
        status: 400,
      });

      await expect(
        superAdminApi.createTenant({
          id: '-starts-with-hyphen',
          password: 'Password1234',
        })
      ).rejects.toMatchObject({
        status: 400,
      });
    });

    test('GET /api/tenants/:id - super admin can get tenant details', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenant = await superAdminApi.getTenant(defaultTestTenant.id);

      expect(tenant.id).toBe(defaultTestTenant.id);
      expect(tenant).toHaveProperty('enabled');
      expect(tenant).toHaveProperty('status');
      expect(tenant).toHaveProperty('created_at');
    });

    test('GET /api/tenants/:id - tenant can get own details', async ({ tenantApi }) => {
      const tenant = await tenantApi.getTenant(defaultTestTenant.id);

      expect(tenant.id).toBe(defaultTestTenant.id);
    });

    test('GET /api/tenants/:id - tenant cannot get other tenant details', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create another tenant
      const otherTenantId = uniqueTestId('other');
      await superAdminApi.createTenant({
        id: otherTenantId,
        password: 'Password123!',
      });

      // Try to access from the default tenant
      await expect(tenantApi.getTenant(otherTenantId)).rejects.toMatchObject({
        status: 403,
      });

      // Cleanup
      await redis.cleanupTenant(otherTenantId);
    });

    test('GET /api/tenants/:id - non-existent tenant returns 404', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      await expect(superAdminApi.getTenant('non-existent-tenant')).rejects.toMatchObject({
        status: 404,
      });
    });

    test('PUT /api/tenants/:id - super admin can update tenant', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a tenant to update
      const tenantId = uniqueTestId('update');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'Password1234',
      });

      // Update metadata - returns {updated: true}
      await superAdminApi.updateTenant(tenantId, {
        metadata: {
          company_name: 'Updated Corp',
        },
      });

      // Verify the update by fetching tenant
      const tenant = await superAdminApi.getTenant(tenantId);
      expect(tenant.metadata?.company_name).toBe('Updated Corp');

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('DELETE /api/tenants/:id - super admin can delete tenant', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a tenant to delete
      const tenantId = uniqueTestId('delete');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'Password123!',
      });

      // Delete it
      await superAdminApi.deleteTenant(tenantId);

      // Verify it's gone
      await expect(superAdminApi.getTenant(tenantId)).rejects.toMatchObject({
        status: 404,
      });
    });

    test('DELETE /api/tenants/:id - tenant cannot delete themselves', async ({ tenantApi }) => {
      await expect(tenantApi.deleteTenant(defaultTestTenant.id)).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('Tenant Status', () => {
    test('PUT /api/tenants/:id/status - super admin can suspend tenant', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('suspend');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'Password123!',
      });

      await superAdminApi.updateTenantStatus(tenantId, 'suspended');

      const tenant = await superAdminApi.getTenant(tenantId);
      expect(tenant.status).toBe('suspended');

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('PUT /api/tenants/:id/enabled - super admin can disable tenant', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('disable');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'Password123!',
      });

      await superAdminApi.setTenantEnabled(tenantId, false);

      const tenant = await superAdminApi.getTenant(tenantId);
      expect(tenant.enabled).toBe(false);

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('PUT /api/tenants/:id/status - tenant cannot change own status', async ({ tenantApi }) => {
      await expect(
        tenantApi.updateTenantStatus(defaultTestTenant.id, 'suspended')
      ).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('Tenant Password', () => {
    test('PUT /api/tenants/:id/password - super admin can set tenant password', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('password');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'OldPassword123!',
      });

      // Update password
      await superAdminApi.updateTenantPassword(tenantId, 'NewPassword456!');

      // Verify login with new password works
      const client = (await import('../../../helpers/fh-admin-api.helper')).FhAdminApiClient;
      const testClient = new client();
      await testClient.init();
      const response = await testClient.loginAsTenant(tenantId, 'NewPassword456!');
      expect(response).toHaveProperty('token');
      await testClient.dispose();

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('PUT /api/tenants/:id/password/change - tenant can change own password with current password', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('pwchange');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'OldPassword123!',
      });

      // Login as the new tenant
      const client = (await import('../../../helpers/fh-admin-api.helper')).FhAdminApiClient;
      const testClient = new client();
      await testClient.init();
      await testClient.loginAsTenant(tenantId, 'OldPassword123!');

      // Change password
      await testClient.changeTenantPassword(tenantId, 'OldPassword123!', 'NewPassword789!');
      await testClient.dispose();

      // Verify new password works
      const verifyClient = new client();
      await verifyClient.init();
      const response = await verifyClient.loginAsTenant(tenantId, 'NewPassword789!');
      expect(response).toHaveProperty('token');
      await verifyClient.dispose();

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });

    test('PUT /api/tenants/:id/password/change - requires correct current password', async ({
      tenantApi,
    }) => {
      await expect(
        tenantApi.changeTenantPassword(defaultTestTenant.id, 'wrongpassword', 'NewPassword123!')
      ).rejects.toMatchObject({
        status: 401,
      });
    });
  });

  test.describe('Tenant Profile', () => {
    test('GET /api/tenants/:id/profile - tenant can get own profile', async ({ tenantApi }) => {
      const profile = await tenantApi.getTenantProfile(defaultTestTenant.id);

      // Profile may or may not have email depending on setup
      expect(profile).toBeDefined();
    });

    test('PUT /api/tenants/:id/profile - tenant can update own profile', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenantId = uniqueTestId('profile');
      await superAdminApi.createTenant({
        id: tenantId,
        password: 'Password123!',
      });

      // Login as the new tenant
      const client = (await import('../../../helpers/fh-admin-api.helper')).FhAdminApiClient;
      const testClient = new client();
      await testClient.init();
      await testClient.loginAsTenant(tenantId, 'Password123!');

      // Update profile
      await testClient.updateTenantProfile(tenantId, 'newemail@example.com');
      await testClient.dispose();

      // Verify
      const profile = await superAdminApi.getTenantProfile(tenantId);
      expect(profile.email).toBe('newemail@example.com');

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });
  });

  test.describe('Tenant Metadata', () => {
    test('GET /api/tenants/:id/metadata - can get tenant metadata', async ({ tenantApi }) => {
      const metadata = await tenantApi.getTenantMetadata(defaultTestTenant.id);

      expect(metadata).toBeDefined();
      expect(typeof metadata).toBe('object');
    });

    test('PUT /api/tenants/:id/metadata - tenant can update own metadata', async ({
      tenantApi,
    }) => {
      await tenantApi.updateTenantMetadata(defaultTestTenant.id, {
        custom_field: 'custom_value',
      });

      const metadata = await tenantApi.getTenantMetadata(defaultTestTenant.id);
      expect(metadata.custom_field).toBe('custom_value');
    });
  });

  test.describe('Tenant Quota (Agency Tier Only)', () => {
    // NOTE: Per-tenant quota management is only available for Agency tier licenses
    // These tests will fail with 403 if not on Agency tier

    test('GET /api/tenants/:id/quota - returns 403 for non-agency tier', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Per-tenant quota is agency-tier only
      // If on agency tier, this would return the quota
      // If on other tiers, returns 403
      try {
        const quota = await superAdminApi.getTenantQuota(defaultTestTenant.id);
        // If we get here, we're on agency tier - validate the response
        expect(quota).toHaveProperty('max_routes');
        expect(quota).toHaveProperty('max_domains');
      } catch (error) {
        // Expected for non-agency tiers
        expect((error as { status: number }).status).toBe(403);
      }
    });

    test('GET /api/tenants/:id/quota - tenant cannot get quota endpoint', async ({ tenantApi }) => {
      // Tenants cannot access quota endpoint at all
      await expect(tenantApi.getTenantQuota(defaultTestTenant.id)).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('Tenant Audit', () => {
    test('GET /api/tenants/:id/audit - can get audit log', async ({ tenantApi }) => {
      const auditLog = await tenantApi.getAuditLog(defaultTestTenant.id);

      expect(Array.isArray(auditLog)).toBe(true);
    });
  });
});
