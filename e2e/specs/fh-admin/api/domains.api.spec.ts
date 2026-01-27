import { test, expect, uniqueTestId } from '../../../fixtures/api.fixture';
import { defaultTestTenant } from '../../../fixtures/test-data';

/**
 * Domains API Tests
 *
 * Tests domain management endpoints including:
 * - Domain CRUD operations
 * - Domain verification (DNS)
 * - DNS configuration
 */

test.describe('Domains API', () => {
  test.describe('Domain List', () => {
    test('GET /api/domains - super admin can list all domains', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domains = await superAdminApi.listDomains();

      expect(Array.isArray(domains)).toBe(true);
    });

    test('GET /api/domains - tenant can list their domains', async ({ tenantApi }) => {
      const domains = await tenantApi.listDomains(defaultTestTenant.id);

      expect(Array.isArray(domains)).toBe(true);
    });

    test('GET /api/domains?tenant_id= - can filter domains by tenant', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a test domain to ensure there's at least one
      const domainName = `${uniqueTestId('filter')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const domains = await superAdminApi.listDomains(defaultTestTenant.id);

      expect(Array.isArray(domains)).toBe(true);
      // Should find our domain
      const found = domains.find((d) => d.domain === domainName);
      expect(found).toBeDefined();
      expect(found?.tenant_id).toBe(defaultTestTenant.id);

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });
  });

  test.describe('Domain CRUD', () => {
    test('POST /api/domains - super admin can create domain', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('domain')}.example.com`;

      const domain = await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      expect(domain.domain).toBe(domainName);
      expect(domain.tenant_id).toBe(defaultTestTenant.id);

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('POST /api/domains - tenant can create domain for themselves', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-domain')}.example.com`;

      const domain = await tenantApi.createDomain(domainName, defaultTestTenant.id);

      expect(domain.domain).toBe(domainName);
      expect(domain.tenant_id).toBe(defaultTestTenant.id);

      // Cleanup using super admin
      await superAdminApi.deleteDomain(domainName);
    });

    test('POST /api/domains - domain name must be unique', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('unique')}.example.com`;

      // Create first domain
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      // Try to create duplicate
      await expect(
        superAdminApi.createDomain(domainName, defaultTestTenant.id)
      ).rejects.toMatchObject({
        status: 409, // Conflict
      });

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/domains/:domain - super admin can get domain details', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('get')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const domain = await superAdminApi.getDomain(domainName);

      expect(domain.domain).toBe(domainName);
      expect(domain.tenant_id).toBe(defaultTestTenant.id);
      expect(domain).toHaveProperty('verified');

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/domains/:domain - tenant can get their own domain', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('own')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const domain = await tenantApi.getDomain(domainName);

      expect(domain.domain).toBe(domainName);

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/domains/:domain - tenant cannot get other tenant domain', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create another tenant
      const otherTenantId = uniqueTestId('other');
      await superAdminApi.createTenant({
        id: otherTenantId,
        password: 'Password123456!',
      });

      const domainName = `${uniqueTestId('other-domain')}.example.com`;
      await superAdminApi.createDomain(domainName, otherTenantId);

      // Try to access from the default tenant
      await expect(tenantApi.getDomain(domainName)).rejects.toMatchObject({
        status: 403,
      });

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
      await redis.cleanupTenant(otherTenantId);
    });

    test('GET /api/domains/:domain - non-existent domain returns 404', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      await expect(superAdminApi.getDomain('nonexistent.example.com')).rejects.toMatchObject({
        status: 404,
      });
    });

    test('DELETE /api/domains/:domain - super admin can delete domain', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('delete')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      await superAdminApi.deleteDomain(domainName);

      // Verify it's gone
      await expect(superAdminApi.getDomain(domainName)).rejects.toMatchObject({
        status: 404,
      });
    });

    test('DELETE /api/domains/:domain - tenant can delete their own domain', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-delete')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      await tenantApi.deleteDomain(domainName);

      // Verify it's gone
      await expect(superAdminApi.getDomain(domainName)).rejects.toMatchObject({
        status: 404,
      });
    });

    test('DELETE /api/domains/:domain - tenant cannot delete other tenant domain', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create another tenant
      const otherTenantId = uniqueTestId('other');
      await superAdminApi.createTenant({
        id: otherTenantId,
        password: 'Password123456!',
      });

      const domainName = `${uniqueTestId('other')}.example.com`;
      await superAdminApi.createDomain(domainName, otherTenantId);

      // Try to delete from the default tenant
      await expect(tenantApi.deleteDomain(domainName)).rejects.toMatchObject({
        status: 403,
      });

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
      await redis.cleanupTenant(otherTenantId);
    });
  });

  test.describe('Domain Verification', () => {
    test('POST /api/domains/:domain/verify - can initiate verification', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('verify')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const result = await superAdminApi.initiateDomainVerification(domainName);

      // API returns verification_token, cname_record, cname_target, and instructions
      expect(result).toHaveProperty('verification_token');
      expect(result.verification_token).toBeTruthy();
      expect(result).toHaveProperty('instructions');
      expect(result).toHaveProperty('cname_record');
      expect(result).toHaveProperty('cname_target');

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/domains/:domain/verify/status - can check verification status', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('verify-status')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      // Initiate verification first
      await superAdminApi.initiateDomainVerification(domainName);

      const status = await superAdminApi.getDomainVerificationStatus(domainName);

      expect(status).toHaveProperty('verified');
      // New domain should not be verified yet
      expect(status.verified).toBe(false);

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });
  });

  test.describe('Domain Transfer', () => {
    test('POST /api/domains/:domain/transfer - super admin can transfer domain', async ({
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create two tenants
      const tenant1Id = uniqueTestId('transfer-from');
      const tenant2Id = uniqueTestId('transfer-to');
      await superAdminApi.createTenant({ id: tenant1Id, password: 'Password123456!' });
      await superAdminApi.createTenant({ id: tenant2Id, password: 'Password123456!' });

      const domainName = `${uniqueTestId('transfer')}.example.com`;
      await superAdminApi.createDomain(domainName, tenant1Id);

      // Transfer the domain
      await superAdminApi.transferDomain(domainName, tenant2Id);

      // Verify ownership changed
      const domain = await superAdminApi.getDomain(domainName);
      expect(domain.tenant_id).toBe(tenant2Id);

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
      await redis.cleanupTenant(tenant1Id);
      await redis.cleanupTenant(tenant2Id);
    });

    test('POST /api/domains/:domain/transfer - tenant cannot transfer domain', async ({
      tenantApi,
      superAdminApi,
      redis,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const tenant2Id = uniqueTestId('transfer-to');
      await superAdminApi.createTenant({ id: tenant2Id, password: 'Password123456!' });

      const domainName = `${uniqueTestId('no-transfer')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      // Tenant should not be able to transfer
      await expect(tenantApi.transferDomain(domainName, tenant2Id)).rejects.toMatchObject({
        status: 403,
      });

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
      await redis.cleanupTenant(tenant2Id);
    });
  });

  test.describe('DNS', () => {
    test('GET /api/domains/:domain/dns/check - can check DNS configuration', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('dns')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const dnsCheck = await superAdminApi.checkDomainDns(domainName);

      // API returns dns_configured, not configured
      expect(dnsCheck).toHaveProperty('dns_configured');
      // Since it's a fake domain, DNS should not be configured
      expect(dnsCheck.dns_configured).toBe(false);
      expect(dnsCheck).toHaveProperty('server_ip');

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/domains/:domain/dns/instructions - can get DNS instructions', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('dns-instructions')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const instructions = await superAdminApi.getDnsInstructions(domainName);

      expect(instructions).toHaveProperty('instructions');
      expect(instructions.instructions).toBeTruthy();

      // Cleanup
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/dns/server-ip - can get server IP', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const serverIp = await superAdminApi.getServerIp();

      // API returns server_ip, not ip
      expect(serverIp).toHaveProperty('server_ip');
      // Should be a valid IP address format
      expect((serverIp as { server_ip: string }).server_ip).toMatch(
        /^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$/
      );
    });
  });
});
