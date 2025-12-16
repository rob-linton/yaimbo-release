import 'package:flutter_test/flutter_test.dart';

import 'package:fh_admin/models/tenant.dart';

void main() {
  group('Tenant model', () {
    test('creates from JSON', () {
      final json = {
        'id': 'test-tenant',
        'enabled': true,
        'status': 'active',
        'created_at': 1700000000,
        'metadata': {'plan': 'pro'},
        'config': {},
        'quota': {},
        'routes': [],
        'domains': ['example.com'],
        'has_password': true,
      };

      final tenant = Tenant.fromJson(json);

      expect(tenant.id, 'test-tenant');
      expect(tenant.enabled, true);
      expect(tenant.status, 'active');
      expect(tenant.createdAt, 1700000000);
      expect(tenant.metadata['plan'], 'pro');
      expect(tenant.domains, ['example.com']);
      expect(tenant.hasPassword, true);
    });

    test('computed properties work', () {
      final tenant = Tenant(
        id: 'acme',
        metadata: {'company_name': 'Acme Corp', 'plan': 'enterprise'},
        routes: [
          TenantRoute(id: 'route1', host: '*', pathPrefix: '/'),
        ],
        domains: ['acme.com', 'api.acme.com'],
      );

      expect(tenant.displayName, 'Acme Corp');
      expect(tenant.plan, 'enterprise');
      expect(tenant.routeCount, 1);
      expect(tenant.domainCount, 2);
    });

    test('TenantStatus fromString works', () {
      expect(TenantStatus.fromString('active'), TenantStatus.active);
      expect(TenantStatus.fromString('suspended'), TenantStatus.suspended);
      expect(TenantStatus.fromString('ACTIVE'), TenantStatus.active);
      expect(TenantStatus.fromString('unknown'), TenantStatus.active); // default
    });
  });
}
