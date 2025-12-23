import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Predefined plan definition
class PlanDefinition {
  final String id;
  final String name;
  final String description;
  final Map<String, int> quotas;
  final bool selectable;
  final int displayOrder;
  final String? badge;

  const PlanDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.quotas,
    this.selectable = true,
    this.displayOrder = 0,
    this.badge,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'quotas': quotas,
        'selectable': selectable,
        'display_order': displayOrder,
        if (badge != null) 'badge': badge,
      };
}

/// Hardcoded plan definitions
const defaultPlans = <String, PlanDefinition>{
  'free': PlanDefinition(
    id: 'free',
    name: 'Free',
    description: 'Perfect for getting started and small projects',
    quotas: {
      'max_routes': 3,
      'max_domains': 1,
      'max_rps': 100,
      'max_apikeys': 2,
      'max_bandwidth': 10,
    },
    selectable: true,
    displayOrder: 1,
  ),
  'pro': PlanDefinition(
    id: 'pro',
    name: 'Pro',
    description: 'For growing teams and production workloads',
    quotas: {
      'max_routes': 25,
      'max_domains': 10,
      'max_rps': 1000,
      'max_apikeys': 10,
      'max_bandwidth': 100,
    },
    selectable: true,
    displayOrder: 2,
    badge: 'Popular',
  ),
  'enterprise': PlanDefinition(
    id: 'enterprise',
    name: 'Enterprise',
    description: 'For large organizations with custom requirements',
    quotas: {
      'max_routes': 100,
      'max_domains': 50,
      'max_rps': 10000,
      'max_apikeys': 50,
      'max_bandwidth': 1000,
    },
    selectable: true,
    displayOrder: 3,
  ),
  'custom': PlanDefinition(
    id: 'custom',
    name: 'Custom',
    description: 'Custom quota configuration set by administrator',
    quotas: {},
    selectable: false,
    displayOrder: 99,
  ),
};

class PlanHandlers {
  final RedisService redisService;
  final AuthService authService;

  PlanHandlers({
    required this.redisService,
    required this.authService,
  });

  /// GET /api/plans - List available plans
  Future<Response> listPlans(Request request) async {
    // Any authenticated user can list plans
    final session = getSession(request);
    if (session == null) {
      return Response(
        401,
        body: jsonEncode({'error': 'Not authenticated'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Get plans sorted by display order
    final plans = defaultPlans.values.toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

    return Response.ok(
      jsonEncode({'plans': plans.map((p) => p.toJson()).toList()}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/plan` - Get tenant's current plan
  Future<Response> getTenantPlan(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
    final quota = await redisService.hgetall('fh:tenant:$id:quota');

    final planId = metadata['plan'] ?? 'custom';
    final isCustom = quota['_custom'] == 'true';
    final planChangedAt = metadata['plan_changed_at'];

    // Get plan details
    final plan = defaultPlans[planId];

    return Response.ok(
      jsonEncode({
        'plan_id': planId,
        'plan_name': plan?.name ?? 'Custom',
        'plan_description': plan?.description,
        'is_custom': isCustom,
        'plan_changed_at': planChangedAt != null ? int.tryParse(planChangedAt) : null,
        'quotas': quota..remove('_custom'),
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/plan` - Change tenant's plan
  Future<Response> updateTenantPlan(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final newPlanId = json['plan_id'] as String?;

      if (newPlanId == null || newPlanId.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'plan_id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Validate plan exists and is selectable
      final plan = defaultPlans[newPlanId];
      if (plan == null) {
        return Response(
          400,
          body: jsonEncode({'error': 'Invalid plan: $newPlanId'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!plan.selectable) {
        return Response(
          400,
          body: jsonEncode({'error': 'Plan $newPlanId is not selectable'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get previous state
      final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
      final previousPlan = metadata['plan'] ?? 'custom';

      // Update metadata with new plan
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hset('fh:tenant:$id:metadata', 'plan', newPlanId);
      await redisService.hset('fh:tenant:$id:metadata', 'plan_changed_at', now.toString());

      // Update quotas to plan defaults
      await redisService.del('fh:tenant:$id:quota');
      if (plan.quotas.isNotEmpty) {
        await redisService.hmset(
          'fh:tenant:$id:quota',
          plan.quotas.map((k, v) => MapEntry(k, v.toString())),
        );
      }
      // Note: We do NOT set _custom flag since this is a plan selection

      // Audit log entry
      await _auditLog(id, 'plan_changed', {
        'previous_plan': previousPlan,
        'new_plan': newPlanId,
        'quotas_updated': true,
      });

      return Response.ok(
        jsonEncode({
          'success': true,
          'plan_id': newPlanId,
          'plan_name': plan.name,
          'quotas_updated': true,
          'previous_plan': previousPlan,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid request: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// Add an entry to the tenant's audit log
  Future<void> _auditLog(String tenantId, String action, Map<String, dynamic> details) async {
    final entry = {
      'action': action,
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      ...details,
    };
    await redisService.lpush('fh:tenant:$tenantId:audit', jsonEncode(entry));
    // Keep only last 100 entries
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }
}
