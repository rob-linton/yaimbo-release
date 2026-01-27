import { test, expect, uniqueTestId } from '../../../fixtures/api.fixture';
import { defaultTestTenant } from '../../../fixtures/test-data';

/**
 * Routes API Tests
 *
 * Tests route management endpoints including:
 * - Route CRUD operations
 * - Route health status
 * - Route reordering
 */

test.describe('Routes API', () => {
  test.describe('Route List', () => {
    test('GET /api/tenants/:id/routes - super admin can list routes', async ({ superAdminApi }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const routes = await superAdminApi.listRoutes(defaultTestTenant.id);

      expect(Array.isArray(routes)).toBe(true);
    });

    test('GET /api/tenants/:id/routes - tenant can list their routes', async ({ tenantApi }) => {
      const routes = await tenantApi.listRoutes(defaultTestTenant.id);

      expect(Array.isArray(routes)).toBe(true);
    });

    test('GET /api/tenants/:id/routes - tenant cannot list other tenant routes', async ({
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

      await expect(tenantApi.listRoutes(otherTenantId)).rejects.toMatchObject({
        status: 403,
      });

      await redis.cleanupTenant(otherTenantId);
    });
  });

  test.describe('Route CRUD', () => {
    test('POST /api/tenants/:id/routes - super admin can create route', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // First create a domain for the route
      const domainName = `${uniqueTestId('route-domain')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const route = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/api',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 100,
        enabled: true,
      });

      expect(route).toHaveProperty('id');
      expect(route.host).toBe(domainName);
      expect(route.path_prefix).toBe('/api');
      expect(route.enabled).toBe(true);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, route.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('POST /api/tenants/:id/routes - tenant can create route for themselves', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-route')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const route = await tenantApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/',
        upstreams: [{ url: 'http://localhost:8080', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      expect(route).toHaveProperty('id');
      expect(route.host).toBe(domainName);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, route.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('POST /api/tenants/:id/routes - can create route with wildcard host', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a domain for wildcard matching
      const domainName = `${uniqueTestId('wildcard')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      // Create route with wildcard pattern
      const route = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: `*.${domainName}`,
        path_prefix: '/',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 100,
        enabled: true,
      });

      expect(route).toHaveProperty('id');

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, route.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/tenants/:id/routes/:rid - super admin can get route details', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('get-route')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/test',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 75,
        enabled: true,
      });

      const route = await superAdminApi.getRoute(defaultTestTenant.id, created.id);

      expect(route.id).toBe(created.id);
      expect(route.host).toBe(domainName);
      expect(route.path_prefix).toBe('/test');

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, created.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('GET /api/tenants/:id/routes/:rid - non-existent route returns 404', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      await expect(
        superAdminApi.getRoute(defaultTestTenant.id, 'non-existent-route-id')
      ).rejects.toMatchObject({
        status: 404,
      });
    });

    test('PUT /api/tenants/:id/routes/:rid - super admin can update route', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('update-route')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/old',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      const updated = await superAdminApi.updateRoute(defaultTestTenant.id, created.id, {
        path_prefix: '/new',
        priority: 100,
      });

      expect(updated.path_prefix).toBe('/new');
      expect(updated.priority).toBe(100);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, created.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('PUT /api/tenants/:id/routes/:rid - tenant can update their route', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-update')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/original',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      const updated = await tenantApi.updateRoute(defaultTestTenant.id, created.id, {
        enabled: false,
      });

      expect(updated.enabled).toBe(false);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, created.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('DELETE /api/tenants/:id/routes/:rid - super admin can delete route', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('delete-route')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/delete-me',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      await superAdminApi.deleteRoute(defaultTestTenant.id, created.id);

      // Verify it's gone
      await expect(
        superAdminApi.getRoute(defaultTestTenant.id, created.id)
      ).rejects.toMatchObject({
        status: 404,
      });

      // Cleanup domain
      await superAdminApi.deleteDomain(domainName);
    });

    test('DELETE /api/tenants/:id/routes/:rid - tenant can delete their route', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-delete')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/delete-me',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      await tenantApi.deleteRoute(defaultTestTenant.id, created.id);

      // Verify it's gone
      await expect(
        superAdminApi.getRoute(defaultTestTenant.id, created.id)
      ).rejects.toMatchObject({
        status: 404,
      });

      // Cleanup domain
      await superAdminApi.deleteDomain(domainName);
    });
  });

  test.describe('Route Health', () => {
    test('GET /api/tenants/:id/routes/health - can get all routes health status', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const health = await superAdminApi.getRoutesHealth(defaultTestTenant.id);

      expect(Array.isArray(health)).toBe(true);
    });

    test('GET /api/tenants/:id/routes/:rid/health - can get specific route health', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('health-route')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);
      const created = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/health-test',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      const health = await superAdminApi.getRouteHealth(defaultTestTenant.id, created.id);

      expect(health).toHaveProperty('route_id');
      expect(health.route_id).toBe(created.id);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, created.id);
      await superAdminApi.deleteDomain(domainName);
    });
  });

  test.describe('Route Reordering', () => {
    test('POST /api/tenants/:id/routes/reorder - super admin can reorder routes', async ({
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      // Create a domain and two routes
      const domainName = `${uniqueTestId('reorder')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const route1 = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/first',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 100,
        enabled: true,
      });

      const route2 = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/second',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      // Reorder: route2 should come first now
      await superAdminApi.reorderRoutes(defaultTestTenant.id, [route2.id, route1.id]);

      // Verify order changed by getting routes
      const routes = await superAdminApi.listRoutes(defaultTestTenant.id);
      const reorderedRoutes = routes.filter(
        (r) => r.id === route1.id || r.id === route2.id
      );

      // route2 should have higher priority now
      const r1 = reorderedRoutes.find((r) => r.id === route1.id);
      const r2 = reorderedRoutes.find((r) => r.id === route2.id);
      expect(r2!.priority).toBeGreaterThan(r1!.priority);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, route1.id);
      await superAdminApi.deleteRoute(defaultTestTenant.id, route2.id);
      await superAdminApi.deleteDomain(domainName);
    });

    test('POST /api/tenants/:id/routes/reorder - tenant can reorder their routes', async ({
      tenantApi,
      superAdminApi,
    }) => {
      test.skip(!superAdminApi.isAuthenticated(), 'Super admin not authenticated - yaimbo-web portal may not be running');

      const domainName = `${uniqueTestId('tenant-reorder')}.example.com`;
      await superAdminApi.createDomain(domainName, defaultTestTenant.id);

      const route1 = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/a',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 100,
        enabled: true,
      });

      const route2 = await superAdminApi.createRoute(defaultTestTenant.id, {
        host: domainName,
        path_prefix: '/b',
        upstreams: [{ url: 'http://localhost:3000', weight: 1 }],
        priority: 50,
        enabled: true,
      });

      // Tenant reorders
      await tenantApi.reorderRoutes(defaultTestTenant.id, [route2.id, route1.id]);

      // Cleanup
      await superAdminApi.deleteRoute(defaultTestTenant.id, route1.id);
      await superAdminApi.deleteRoute(defaultTestTenant.id, route2.id);
      await superAdminApi.deleteDomain(domainName);
    });
  });
});
