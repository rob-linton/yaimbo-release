import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Plan definition with pricing
class PlanDefinition {
  final String id;
  final String name;
  final String description;
  final Map<String, int> quotas;
  final int priceMonthly; // cents, 0 = free, -1 = custom/contact
  final int? priceYearly; // cents, optional
  final List<String> features;
  final bool selectable;
  final int displayOrder;
  final String? badge;

  const PlanDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.quotas,
    this.priceMonthly = 0,
    this.priceYearly,
    this.features = const [],
    this.selectable = true,
    this.displayOrder = 0,
    this.badge,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'quotas': quotas,
        'price_monthly': priceMonthly,
        if (priceYearly != null) 'price_yearly': priceYearly,
        'features': features,
        'selectable': selectable,
        'display_order': displayOrder,
        if (badge != null) 'badge': badge,
      };

  factory PlanDefinition.fromRedis(String id, Map<String, String?> data) {
    Map<String, int> quotas = {};
    if (data['quotas'] != null) {
      final quotaJson = jsonDecode(data['quotas']!) as Map<String, dynamic>;
      quotas = quotaJson.map((k, v) => MapEntry(k, v as int));
    }

    List<String> features = [];
    if (data['features'] != null) {
      features = (jsonDecode(data['features']!) as List).cast<String>();
    }

    return PlanDefinition(
      id: id,
      name: data['name'] ?? id,
      description: data['description'] ?? '',
      quotas: quotas,
      priceMonthly: int.tryParse(data['price_monthly'] ?? '0') ?? 0,
      priceYearly: data['price_yearly'] != null
          ? int.tryParse(data['price_yearly']!)
          : null,
      features: features,
      selectable: data['selectable'] == 'true',
      displayOrder: int.tryParse(data['display_order'] ?? '0') ?? 0,
      badge: data['badge'],
    );
  }
}

/// Default plans with pricing (seeded to Redis on first load)
const _defaultPlansForSeeding = <PlanDefinition>[
  PlanDefinition(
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
    priceMonthly: 0,
    features: [
      'Basic routing',
      'SSL/TLS termination',
      'Community support',
    ],
    selectable: true,
    displayOrder: 1,
  ),
  PlanDefinition(
    id: 'starter',
    name: 'Starter',
    description: 'For small teams getting started with production workloads',
    quotas: {
      'max_routes': 10,
      'max_domains': 3,
      'max_rps': 500,
      'max_apikeys': 5,
      'max_bandwidth': 100,
    },
    priceMonthly: 2900, // $29
    priceYearly: 29000, // $290 (2 months free)
    features: [
      'Everything in Free',
      'Priority routing',
      'Email support',
      'Basic analytics',
    ],
    selectable: true,
    displayOrder: 2,
  ),
  PlanDefinition(
    id: 'pro',
    name: 'Pro',
    description: 'For growing teams and production workloads',
    quotas: {
      'max_routes': 50,
      'max_domains': 15,
      'max_rps': 2000,
      'max_apikeys': 20,
      'max_bandwidth': 500,
    },
    priceMonthly: 9900, // $99
    priceYearly: 99000, // $990 (2 months free)
    features: [
      'Everything in Starter',
      'Advanced load balancing',
      'Real-time metrics',
      'Webhook notifications',
      'Priority support',
    ],
    selectable: true,
    displayOrder: 3,
    badge: 'Popular',
  ),
  PlanDefinition(
    id: 'business',
    name: 'Business',
    description: 'For larger teams with advanced requirements',
    quotas: {
      'max_routes': 200,
      'max_domains': 50,
      'max_rps': 10000,
      'max_apikeys': 100,
      'max_bandwidth': 2000,
    },
    priceMonthly: 29900, // $299
    priceYearly: 299000, // $2990 (2 months free)
    features: [
      'Everything in Pro',
      'Custom health checks',
      'Advanced analytics',
      'Dedicated support',
      'SLA guarantee',
    ],
    selectable: true,
    displayOrder: 4,
  ),
  PlanDefinition(
    id: 'enterprise',
    name: 'Enterprise',
    description: 'For large organizations with custom requirements',
    quotas: {
      'max_routes': 1000,
      'max_domains': 200,
      'max_rps': 100000,
      'max_apikeys': 500,
      'max_bandwidth': 0, // Unlimited
    },
    priceMonthly: -1, // Custom pricing
    features: [
      'Everything in Business',
      'Unlimited bandwidth',
      'Custom integrations',
      'Dedicated account manager',
      'On-premise deployment option',
      'Custom SLA',
    ],
    selectable: true,
    displayOrder: 5,
  ),
  PlanDefinition(
    id: 'custom',
    name: 'Custom',
    description: 'Custom quota configuration set by administrator',
    quotas: {},
    priceMonthly: -1,
    features: [],
    selectable: false,
    displayOrder: 99,
  ),
];

class PlanHandlers {
  final RedisService redisService;
  final AuthService authService;

  PlanHandlers({
    required this.redisService,
    required this.authService,
  });

  /// Seed default plans if none exist in Redis
  Future<void> _seedDefaultPlans() async {
    final existingPlans = await redisService.smembers('fh:plans');
    if (existingPlans.isNotEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final plan in _defaultPlansForSeeding) {
      await redisService.sadd('fh:plans', plan.id);
      await redisService.hmset('fh:plan:${plan.id}', {
        'name': plan.name,
        'description': plan.description,
        'quotas': jsonEncode(plan.quotas),
        'price_monthly': plan.priceMonthly.toString(),
        if (plan.priceYearly != null) 'price_yearly': plan.priceYearly.toString(),
        'features': jsonEncode(plan.features),
        'selectable': plan.selectable.toString(),
        'display_order': plan.displayOrder.toString(),
        if (plan.badge != null) 'badge': plan.badge!,
        'created_at': now.toString(),
        'updated_at': now.toString(),
      });
    }
  }

  /// Get a plan from Redis by ID
  Future<PlanDefinition?> _getPlan(String planId) async {
    final data = await redisService.hgetall('fh:plan:$planId');
    if (data.isEmpty) return null;
    return PlanDefinition.fromRedis(planId, data);
  }

  /// Get all plans from Redis
  Future<List<PlanDefinition>> _getAllPlans() async {
    await _seedDefaultPlans();
    final planIds = await redisService.smembers('fh:plans');
    final plans = <PlanDefinition>[];
    for (final id in planIds) {
      final plan = await _getPlan(id);
      if (plan != null) plans.add(plan);
    }
    plans.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return plans;
  }

  /// GET /api/plans - List available plans
  Future<Response> listPlans(Request request) async {
    final session = getSession(request);
    if (session == null) {
      return Response(
        401,
        body: jsonEncode({'error': 'Not authenticated'}),
        headers: {'content-type': 'application/json'},
      );
    }

    final plans = await _getAllPlans();
    return Response.ok(
      jsonEncode({'plans': plans.map((p) => p.toJson()).toList()}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST /api/plans - Create a new plan (super-admin only)
  Future<Response> create(Request request) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final id = json['id'] as String?;
      if (id == null || id.isEmpty) {
        return Response(
          400,
          body: jsonEncode({'error': 'id is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check ID format (alphanumeric + underscore only)
      if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
        return Response(
          400,
          body: jsonEncode({'error': 'id must be lowercase alphanumeric with underscores, starting with a letter'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Check plan doesn't already exist
      final existing = await redisService.sismember('fh:plans', id);
      if (existing) {
        return Response(
          409,
          body: jsonEncode({'error': 'Plan $id already exists'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final name = json['name'] as String? ?? id;
      final description = json['description'] as String? ?? '';
      final quotas = (json['quotas'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v is int ? v : int.tryParse(v.toString()) ?? 0),
          ) ??
          {};
      final priceMonthly = json['price_monthly'] as int? ?? 0;
      final priceYearly = json['price_yearly'] as int?;
      final features = (json['features'] as List?)?.cast<String>() ?? [];
      final selectable = json['selectable'] as bool? ?? true;
      final displayOrder = json['display_order'] as int? ?? 50;
      final badge = json['badge'] as String?;

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      await redisService.sadd('fh:plans', id);
      await redisService.hmset('fh:plan:$id', {
        'name': name,
        'description': description,
        'quotas': jsonEncode(quotas),
        'price_monthly': priceMonthly.toString(),
        if (priceYearly != null) 'price_yearly': priceYearly.toString(),
        'features': jsonEncode(features),
        'selectable': selectable.toString(),
        'display_order': displayOrder.toString(),
        if (badge != null) 'badge': badge,
        'created_at': now.toString(),
        'updated_at': now.toString(),
      });

      final plan = await _getPlan(id);
      return Response.ok(
        jsonEncode(plan?.toJson()),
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

  /// PUT /api/plans/{id} - Update a plan (super-admin only)
  Future<Response> update(Request request, String planId) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Check plan exists
    final exists = await redisService.sismember('fh:plans', planId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'Plan not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      final updates = <String, String>{'updated_at': now.toString()};

      if (json.containsKey('name')) {
        updates['name'] = json['name'] as String;
      }
      if (json.containsKey('description')) {
        updates['description'] = json['description'] as String;
      }
      if (json.containsKey('quotas')) {
        final quotas = (json['quotas'] as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v is int ? v : int.tryParse(v.toString()) ?? 0),
        );
        updates['quotas'] = jsonEncode(quotas);
      }
      if (json.containsKey('price_monthly')) {
        updates['price_monthly'] = (json['price_monthly'] as int).toString();
      }
      if (json.containsKey('price_yearly')) {
        final py = json['price_yearly'];
        if (py != null) {
          updates['price_yearly'] = (py as int).toString();
        }
      }
      if (json.containsKey('features')) {
        updates['features'] = jsonEncode((json['features'] as List).cast<String>());
      }
      if (json.containsKey('selectable')) {
        updates['selectable'] = (json['selectable'] as bool).toString();
      }
      if (json.containsKey('display_order')) {
        updates['display_order'] = (json['display_order'] as int).toString();
      }
      if (json.containsKey('badge')) {
        final badge = json['badge'] as String?;
        if (badge != null && badge.isNotEmpty) {
          updates['badge'] = badge;
        } else {
          await redisService.hdel('fh:plan:$planId', 'badge');
        }
      }

      for (final entry in updates.entries) {
        await redisService.hset('fh:plan:$planId', entry.key, entry.value);
      }

      final plan = await _getPlan(planId);
      return Response.ok(
        jsonEncode(plan?.toJson()),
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

  /// DELETE /api/plans/{id} - Delete a plan (super-admin only)
  Future<Response> delete(Request request, String planId) async {
    final accessCheck = checkSuperAdmin(request);
    if (accessCheck != null) return accessCheck;

    // Check plan exists
    final exists = await redisService.sismember('fh:plans', planId);
    if (!exists) {
      return Response(
        404,
        body: jsonEncode({'error': 'Plan not found'}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Check no tenants are using this plan
    final tenants = await redisService.smembers('fh:tenants');
    for (final tenantId in tenants) {
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      if (metadata['plan'] == planId) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Cannot delete plan: tenant "$tenantId" is using it',
            'tenant_id': tenantId,
          }),
          headers: {'content-type': 'application/json'},
        );
      }
    }

    await redisService.srem('fh:plans', planId);
    await redisService.del('fh:plan:$planId');

    return Response.ok(
      jsonEncode({'deleted': true, 'plan_id': planId}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// GET `/api/tenants/{id}/plan` - Get tenant's current plan
  Future<Response> getTenantPlan(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
    final quota = await redisService.hgetall('fh:tenant:$id:quota');

    final planId = metadata['plan'] ?? 'free';
    final isCustom = quota['_custom'] == 'true';
    final planChangedAt = metadata['plan_changed_at'];

    // Get plan details from Redis
    final plan = await _getPlan(planId);

    // Get billing cycle information
    final billingCycleStartStr =
        await redisService.get('fh:tenant:$id:billing_cycle_start');
    final lastQuotaBreachStr =
        await redisService.get('fh:tenant:$id:last_quota_breach');

    // Calculate billing cycle end (last day of the month)
    int? billingCycleStart;
    int? billingCycleEnd;
    if (billingCycleStartStr != null) {
      billingCycleStart = int.tryParse(billingCycleStartStr);
      if (billingCycleStart != null) {
        final startDate =
            DateTime.fromMillisecondsSinceEpoch(billingCycleStart * 1000);
        // End of month = first day of next month minus 1 second
        final endDate = DateTime(startDate.year, startDate.month + 1, 1)
            .subtract(const Duration(seconds: 1));
        billingCycleEnd = endDate.millisecondsSinceEpoch ~/ 1000;
      }
    }

    // Calculate current usage metrics
    final bandwidthUsedGb = await _computeMonthlyBandwidth(id);
    final peakRps = await _getPeakRps(id);

    // Get resource usage counts
    final routes = await redisService.hgetall('fh:tenant:$id:routes');
    final domains = await redisService.smembers('fh:tenant:$id:domains');
    final apikeys = await redisService.smembers('fh:tenant:$id:apikeys');

    return Response.ok(
      jsonEncode({
        'plan_id': planId,
        'plan_name': plan?.name ?? 'Custom',
        'plan_description': plan?.description,
        'price_monthly': plan?.priceMonthly,
        'price_yearly': plan?.priceYearly,
        'is_custom': isCustom,
        'plan_changed_at': planChangedAt != null ? int.tryParse(planChangedAt) : null,
        'quotas': quota..remove('_custom'),
        'billing_cycle_start': billingCycleStart,
        'billing_cycle_end': billingCycleEnd,
        'last_quota_breach': lastQuotaBreachStr != null
            ? int.tryParse(lastQuotaBreachStr)
            : null,
        'bandwidth_used_gb': bandwidthUsedGb,
        'peak_rps': peakRps,
        'routes_count': routes.length,
        'domains_count': domains.length,
        'apikeys_count': apikeys.length,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// Compute monthly bandwidth usage in GB
  Future<double> _computeMonthlyBandwidth(String tenantId) async {
    final now = DateTime.now();
    final cycleStartStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_start');

    // Get current bytes
    final bytesInStr =
        await redisService.get('fh:tenant:$tenantId:metrics:bytes:in');
    final bytesOutStr =
        await redisService.get('fh:tenant:$tenantId:metrics:bytes:out');
    final bytesIn = int.tryParse(bytesInStr ?? '0') ?? 0;
    final bytesOut = int.tryParse(bytesOutStr ?? '0') ?? 0;

    // If no billing cycle set, return total bytes as a rough estimate
    if (cycleStartStr == null) {
      return (bytesIn + bytesOut) / (1024 * 1024 * 1024);
    }

    final cycleTimestamp = int.tryParse(cycleStartStr);
    if (cycleTimestamp == null) {
      return (bytesIn + bytesOut) / (1024 * 1024 * 1024);
    }

    final cycleStart = DateTime.fromMillisecondsSinceEpoch(cycleTimestamp * 1000);

    // Check if we're in a new month (cycle should be reset by auto_upgrade_service)
    if (cycleStart.year != now.year || cycleStart.month != now.month) {
      // Cycle not yet reset for new month, return 0
      return 0.0;
    }

    // Calculate usage since cycle start
    final startBytesInStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_in');
    final startBytesOutStr =
        await redisService.get('fh:tenant:$tenantId:billing_cycle_bytes_out');
    final startBytesIn = int.tryParse(startBytesInStr ?? '0') ?? 0;
    final startBytesOut = int.tryParse(startBytesOutStr ?? '0') ?? 0;

    final monthlyBytes = (bytesIn - startBytesIn) + (bytesOut - startBytesOut);

    // Handle edge case where counters may have been reset
    if (monthlyBytes < 0) {
      return (bytesIn + bytesOut) / (1024 * 1024 * 1024);
    }

    return monthlyBytes / (1024 * 1024 * 1024);
  }

  /// Get peak RPS for the tenant (stored by auto_upgrade_service)
  Future<int> _getPeakRps(String tenantId) async {
    final peakRpsStr =
        await redisService.get('fh:tenant:$tenantId:metrics:peak_rps');
    return int.tryParse(peakRpsStr ?? '0') ?? 0;
  }

  /// PUT `/api/tenants/{id}/plan` - Change tenant's plan
  ///
  /// Upgrade/downgrade rules:
  /// - Super-admin can upgrade/downgrade anytime
  /// - Tenant users can upgrade anytime
  /// - Tenant users can only downgrade if 30+ days since last quota breach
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
      final targetPlan = await _getPlan(newPlanId);
      if (targetPlan == null) {
        return Response(
          400,
          body: jsonEncode({'error': 'Invalid plan: $newPlanId'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (!targetPlan.selectable) {
        return Response(
          400,
          body: jsonEncode({'error': 'Plan $newPlanId is not selectable'}),
          headers: {'content-type': 'application/json'},
        );
      }

      // Get previous state and current plan
      final metadata = await redisService.hgetall('fh:tenant:$id:metadata');
      final previousPlanId = metadata['plan'] ?? 'custom';
      final currentPlan = await _getPlan(previousPlanId);

      // Check for downgrade restriction (tenant users only)
      if (!isSuperAdmin(request) && currentPlan != null) {
        final isDowngrade = targetPlan.displayOrder < currentPlan.displayOrder;

        if (isDowngrade) {
          // Check 30-day breach window
          final lastBreachStr =
              await redisService.get('fh:tenant:$id:last_quota_breach');

          if (lastBreachStr != null) {
            final breachTimestamp = int.tryParse(lastBreachStr);
            if (breachTimestamp != null) {
              final breachTime =
                  DateTime.fromMillisecondsSinceEpoch(breachTimestamp * 1000);
              final daysSinceBreach =
                  DateTime.now().difference(breachTime).inDays;

              if (daysSinceBreach < 30) {
                return Response(
                  403,
                  body: jsonEncode({
                    'error':
                        'Cannot downgrade within 30 days of quota breach. Please wait ${30 - daysSinceBreach} more days or contact support.',
                    'days_remaining': 30 - daysSinceBreach,
                    'breach_date': lastBreachStr,
                  }),
                  headers: {'content-type': 'application/json'},
                );
              }
            }
          }
        }
      }

      final previousPlan = previousPlanId;

      // Update metadata with new plan
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await redisService.hset('fh:tenant:$id:metadata', 'plan', newPlanId);
      await redisService.hset('fh:tenant:$id:metadata', 'plan_changed_at', now.toString());

      // Update quotas to plan defaults
      await redisService.del('fh:tenant:$id:quota');
      if (targetPlan.quotas.isNotEmpty) {
        await redisService.hmset(
          'fh:tenant:$id:quota',
          targetPlan.quotas.map((k, v) => MapEntry(k, v.toString())),
        );
      }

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
          'plan_name': targetPlan.name,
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
    await redisService.ltrim('fh:tenant:$tenantId:audit', 0, 99);
  }
}
