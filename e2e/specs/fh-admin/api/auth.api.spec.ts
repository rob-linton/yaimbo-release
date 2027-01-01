import { test, expect } from '../../../fixtures/api.fixture';
import { FhAdminApiClient } from '../../../helpers/fh-admin-api.helper';
import { defaultTestTenant, superAdminCredentials, teamMemberCredentials, hasSuperAdminCredentials } from '../../../fixtures/test-data';

/**
 * Auth API Tests
 *
 * Tests authentication endpoints including:
 * - Tenant login/logout
 * - Super admin login
 * - Team member login
 * - Session management
 * - Setup endpoints (when not initialized)
 */

test.describe('Auth API', () => {
  test.describe('Login Endpoints', () => {
    test('POST /api/auth/login - tenant login with valid credentials', async ({ fhAdminApi }) => {
      const response = await fhAdminApi.loginAsTenant(
        defaultTestTenant.id,
        defaultTestTenant.password
      );

      expect(response).toHaveProperty('token');
      expect(response.is_super_admin).toBe(false);
      expect(response.tenant_id).toBe(defaultTestTenant.id);
    });

    test('POST /api/auth/login - tenant login with invalid password returns 401', async ({ fhAdminApi }) => {
      await expect(
        fhAdminApi.loginAsTenant(defaultTestTenant.id, 'wrong-password')
      ).rejects.toMatchObject({
        status: 401,
      });
    });

    test('POST /api/auth/login - tenant login with non-existent tenant returns 401', async ({ fhAdminApi }) => {
      await expect(
        fhAdminApi.loginAsTenant('non-existent-tenant', 'password')
      ).rejects.toMatchObject({
        status: 401,
      });
    });

    test('POST /api/auth/login - super admin login with valid credentials', async ({ fhAdminApi, superAdminApi }) => {
      test.skip(!hasSuperAdminCredentials(), 'Requires TEST_ADMIN_EMAIL and TEST_ADMIN_PASSWORD in .env');
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const response = await fhAdminApi.loginAsSuperAdmin(
        superAdminCredentials.email,
        superAdminCredentials.password
      );

      expect(response).toHaveProperty('token');
      expect(response.is_super_admin).toBe(true);
    });

    test('POST /api/auth/login - super admin login with invalid password returns 401', async ({ fhAdminApi, superAdminApi }) => {
      test.skip(!hasSuperAdminCredentials(), 'Requires TEST_ADMIN_EMAIL and TEST_ADMIN_PASSWORD in .env');
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      await expect(
        fhAdminApi.loginAsSuperAdmin(superAdminCredentials.email, 'wrong-password')
      ).rejects.toMatchObject({
        status: 401,
      });
    });

    test('POST /api/auth/login - team member login with valid credentials', async ({ fhAdminApi, redis }) => {
      // Setup team member
      const username = 'auth-test-user';
      const password = 'auth-test-pass-123';
      await redis.setupTestUser(defaultTestTenant.id, username, password, 'operator');

      const response = await fhAdminApi.loginAsTeamMember(
        defaultTestTenant.id,
        username,
        password
      );

      expect(response).toHaveProperty('token');
      expect(response.is_super_admin).toBe(false);
      expect(response.tenant_id).toBe(defaultTestTenant.id);
      expect(response.role).toBe('operator');
    });

    test('POST /api/auth/login - team member login with invalid credentials returns 401', async ({ fhAdminApi }) => {
      await expect(
        fhAdminApi.loginAsTeamMember(defaultTestTenant.id, 'nonexistent', 'password')
      ).rejects.toMatchObject({
        status: 401,
      });
    });

    test('POST /api/auth/login - disabled tenant cannot login', async ({ fhAdminApi, redis }) => {
      // Create and disable a tenant
      const tenantId = `test-disabled-${Date.now()}`;
      await redis.setupTestTenant(tenantId, 'password123', { enabled: false });

      await expect(
        fhAdminApi.loginAsTenant(tenantId, 'password123')
      ).rejects.toMatchObject({
        status: 401,
      });

      // Cleanup
      await redis.cleanupTenant(tenantId);
    });
  });

  test.describe('Session Endpoints', () => {
    test('GET /api/auth/session - returns session info for authenticated tenant', async ({ tenantApi }) => {
      const session = await tenantApi.getSession();

      expect(session.is_super_admin).toBe(false);
      expect(session.tenant_id).toBe(defaultTestTenant.id);
    });

    test('GET /api/auth/session - returns session info for super admin', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const session = await superAdminApi.getSession();

      expect(session.is_super_admin).toBe(true);
    });

    test('GET /api/auth/session - unauthenticated request returns 401', async ({ fhAdminApi }) => {
      await expect(fhAdminApi.getSession()).rejects.toMatchObject({
        status: 401,
      });
    });

    test('POST /api/auth/logout - invalidates session', async ({ fhAdminApi }) => {
      // Login first
      await fhAdminApi.loginAsTenant(defaultTestTenant.id, defaultTestTenant.password);

      // Logout
      await fhAdminApi.logout();

      // Session should be invalid now
      await expect(fhAdminApi.getSession()).rejects.toMatchObject({
        status: 401,
      });
    });
  });

  test.describe('Status Endpoints', () => {
    test('GET /api/status - returns API status without auth', async ({ fhAdminApi }) => {
      const status = await fhAdminApi.getStatus();

      expect(status.status).toBe('ok');
      expect(status).toHaveProperty('version');
      expect(status.redis).toBe(true);
    });

    test('GET /api/setup/status - returns setup status', async ({ fhAdminApi }) => {
      const status = await fhAdminApi.getSetupStatus();

      expect(status).toHaveProperty('initialized');
      expect(status).toHaveProperty('needs_setup');
      expect(status).toHaveProperty('account_linked');
    });
  });

  test.describe('Admin Profile Endpoints', () => {
    test('GET /api/admin/profile - super admin can get profile', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const profile = await superAdminApi.getAdminProfile();

      expect(profile).toHaveProperty('email');
      expect(profile.email).toBe(superAdminCredentials.email);
    });

    test('GET /api/admin/profile - tenant cannot access admin profile', async ({ tenantApi }) => {
      await expect(tenantApi.getAdminProfile()).rejects.toMatchObject({
        status: 403,
      });
    });

    test('PUT /api/admin/profile - super admin can update profile', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const originalProfile = await superAdminApi.getAdminProfile();

      // Update with same email (just testing the endpoint works)
      // API returns {success: true} not the updated profile
      await superAdminApi.updateAdminProfile({
        email: originalProfile.email,
      });

      // Verify the profile is still correct
      const updatedProfile = await superAdminApi.getAdminProfile();
      expect(updatedProfile.email).toBe(originalProfile.email);
    });
  });

  test.describe('Admin Password', () => {
    test('PUT /api/admin/password - requires correct current password', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Try to change password with wrong current_password - returns 400 (bad request)
      await expect(
        superAdminApi.changeAdminPassword('wrongcurrent', 'NewPassword123!')
      ).rejects.toMatchObject({
        status: 400,
      });
    });
  });

  test.describe('Admin API Keys', () => {
    test('GET /api/admin/apikeys - super admin can list API keys', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const keys = await superAdminApi.listAdminApiKeys();

      expect(Array.isArray(keys)).toBe(true);
    });

    test('POST /api/admin/apikeys - super admin can create API key', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const keyName = `test-key-${Date.now()}`;
      const created = await superAdminApi.createAdminApiKey(keyName);

      expect(created).toHaveProperty('id');
      expect(created).toHaveProperty('key');
      expect(created.name).toBe(keyName);

      // Key should only be shown once at creation
      expect(created.key).toMatch(/^fh_/);

      // Cleanup - revoke the key
      await superAdminApi.revokeAdminApiKey(created.id);
    });

    test('DELETE /api/admin/apikeys/:kid - super admin can revoke API key', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a key first
      const created = await superAdminApi.createAdminApiKey(`revoke-test-${Date.now()}`);

      // Revoke it
      await superAdminApi.revokeAdminApiKey(created.id);

      // Verify it's gone from the list
      const keys = await superAdminApi.listAdminApiKeys();
      const found = keys.find((k) => k.id === created.id);
      expect(found).toBeUndefined();
    });

    test('GET /api/admin/apikeys - tenant cannot access admin API keys', async ({ tenantApi }) => {
      await expect(tenantApi.listAdminApiKeys()).rejects.toMatchObject({
        status: 403,
      });
    });
  });

  test.describe('API Key Authentication', () => {
    test('API key can be used instead of JWT token', async ({ superAdminApi, redis }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create an admin API key
      const { key } = await superAdminApi.createAdminApiKey(`auth-test-${Date.now()}`);

      // Create a new client and authenticate with API key
      const apiKeyClient = new FhAdminApiClient();
      await apiKeyClient.init();
      apiKeyClient.setApiKey(key!);

      // Should be able to access admin endpoints
      const profile = await apiKeyClient.getAdminProfile();
      expect(profile).toHaveProperty('email');

      await apiKeyClient.dispose();
    });

    test('tenant API key provides operator-level access', async ({ tenantApi, redis }) => {
      const removeLicenseKey = await redis.setupLicenseKey();

      // Create a tenant API key
      const keyName = `tenant-key-${Date.now()}`;
      const created = await tenantApi.createApiKey(defaultTestTenant.id, keyName);

      expect(created).toHaveProperty('key');

      // Create a new client with the API key
      const apiKeyClient = new FhAdminApiClient();
      await apiKeyClient.init();
      apiKeyClient.setApiKey(created.key!);

      // Tenant API keys can access tenant data (but not /api/auth/session)
      // Test by accessing routes endpoint
      const routes = await apiKeyClient.listRoutes(defaultTestTenant.id);
      expect(Array.isArray(routes)).toBe(true);

      // Cleanup
      await tenantApi.revokeApiKey(defaultTestTenant.id, created.id);
      await apiKeyClient.dispose();
      await removeLicenseKey();
    });
  });

  test.describe('Instance Access List', () => {
    test('GET /api/admin/access - super admin can list access users', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const users = await superAdminApi.listAccessUsers();

      expect(Array.isArray(users)).toBe(true);
    });

    test('GET /api/admin/access - tenant cannot access', async ({ tenantApi }) => {
      await expect(tenantApi.listAccessUsers()).rejects.toMatchObject({
        status: 403,
      });
    });
  });
});
