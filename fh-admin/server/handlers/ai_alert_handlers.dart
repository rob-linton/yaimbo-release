import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';
import '../services/ai_alert_service.dart';
import '../services/license_service.dart';
import '../services/yaimbo_email_service.dart';

/// Handlers for AI Assistant Alert configuration endpoints.
///
/// All endpoints require Professional+ tier license.
///
/// Endpoints:
/// - GET /api/tenants/{id}/ai-assistant/alerts - Get full alert state
/// - PUT /api/tenants/{id}/ai-assistant/alerts/config - Update alert config
/// - GET /api/tenants/{id}/ai-assistant/alerts/rules - List alert rules
/// - POST /api/tenants/{id}/ai-assistant/alerts/rules - Create rule
/// - PUT /api/tenants/{id}/ai-assistant/alerts/rules/{rid} - Update rule
/// - DELETE /api/tenants/{id}/ai-assistant/alerts/rules/{rid} - Delete rule
/// - POST /api/tenants/{id}/ai-assistant/alerts/test - Send test alert
/// - GET /api/tenants/{id}/ai-assistant/alerts/history - Get alert history
/// - GET /api/tenants/{id}/ai-assistant/alerts/recipients - Get recipients
/// - PUT /api/tenants/{id}/ai-assistant/alerts/recipients - Update recipients
class AiAlertHandlers {
  final RedisService redisService;
  final AuthService authService;
  final AiAlertService alertService;
  final LicenseService licenseService;
  final YaimboEmailService emailService;

  AiAlertHandlers({
    required this.redisService,
    required this.authService,
    required this.alertService,
    required this.licenseService,
    required this.emailService,
  });

  /// Check if AI Assistant alerts are available for this tenant.
  /// Requires Professional+ tier.
  Future<Response?> _checkAlertAccess(Request request, String tenantId) async {
    // First check tenant access
    final accessCheck = checkTenantAccess(request, tenantId);
    if (accessCheck != null) return accessCheck;

    // Check license tier
    final tier = await licenseService.getCurrentTier();
    final allowedTiers = ['professional', 'business', 'agency'];

    if (!allowedTiers.contains(tier)) {
      return Response(402,
          body: jsonEncode({
            'error': 'ai_alerts_unavailable',
            'message':
                'AI Assistant Alerts require Professional tier or higher. Current tier: $tier',
            'upgrade_url': 'https://yaimbo.example.com/pricing',
          }),
          headers: {'content-type': 'application/json'});
    }

    return null;
  }

  /// GET /api/tenants/{id}/ai-assistant/alerts
  /// Get full alert state (config, recipients, rules, recent history)
  Future<Response> getAlerts(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    try {
      final state = await alertService.getFullAlertState(tenantId);

      return Response.ok(
        jsonEncode(state),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'get_alerts_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/alerts/config
  /// Update alert configuration
  Future<Response> updateConfig(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final config = AlertConfig(
        enabled: json['enabled'] as bool? ?? false,
        includeSuperAdmin: json['include_super_admin'] as bool? ?? true,
        minSeverity:
            AlertSeverity.fromString(json['min_severity'] as String? ?? 'warning'),
        cooldownHours: json['cooldown_hours'] as int? ?? 4,
        digestMode:
            DigestMode.fromString(json['digest_mode'] as String? ?? 'immediate'),
      );

      await alertService.updateConfig(tenantId, config);

      return Response.ok(
        jsonEncode({'success': true, 'config': config.toJson()}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'update_config_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/alerts/rules
  /// List all alert rules
  Future<Response> listRules(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    try {
      final rules = await alertService.getRules(tenantId);

      return Response.ok(
        jsonEncode({
          'rules': rules.map((r) => r.toJson()).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'list_rules_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/alerts/rules
  /// Create a new alert rule
  Future<Response> createRule(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      // Validate required fields
      final name = json['name'] as String?;
      if (name == null || name.isEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'validation_failed',
              'message': 'Rule name is required',
            }),
            headers: {'content-type': 'application/json'});
      }

      final rule = AlertRule.fromJson(json);
      final created = await alertService.createRule(tenantId, rule);

      return Response.ok(
        jsonEncode({'success': true, 'rule': created.toJson()}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'create_rule_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/alerts/rules/{ruleId}
  /// Update an existing alert rule
  Future<Response> updateRule(
      Request request, String tenantId, String ruleId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final rule = AlertRule.fromJson(json);
      final updated = await alertService.updateRule(tenantId, ruleId, rule);

      if (updated == null) {
        return Response(404,
            body: jsonEncode({
              'error': 'rule_not_found',
              'message': 'Alert rule not found: $ruleId',
            }),
            headers: {'content-type': 'application/json'});
      }

      return Response.ok(
        jsonEncode({'success': true, 'rule': updated.toJson()}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'update_rule_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// DELETE /api/tenants/{id}/ai-assistant/alerts/rules/{ruleId}
  /// Delete an alert rule
  Future<Response> deleteRule(
      Request request, String tenantId, String ruleId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final deleted = await alertService.deleteRule(tenantId, ruleId);

      if (!deleted) {
        return Response(404,
            body: jsonEncode({
              'error': 'rule_not_found',
              'message': 'Alert rule not found: $ruleId',
            }),
            headers: {'content-type': 'application/json'});
      }

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'delete_rule_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/alerts/test
  /// Send a test alert to configured recipients
  Future<Response> sendTestAlert(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      // Get recipients
      final recipients = await alertService.getRecipients(tenantId);
      final config = await alertService.getConfig(tenantId);

      if (recipients.isEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'no_recipients',
              'message': 'No alert recipients configured. Add recipients first.',
            }),
            headers: {'content-type': 'application/json'});
      }

      // Check if email service is available
      if (!await emailService.isAvailable()) {
        return Response(503,
            body: jsonEncode({
              'error': 'email_unavailable',
              'message':
                  'Email service not available. Link your Yaimbo account first.',
            }),
            headers: {'content-type': 'application/json'});
      }

      // Get tenant name for the email
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final tenantName = metadata['company_name'] ?? tenantId;

      // Send test alert to all recipients
      final results = <String, bool>{};
      for (final email in recipients) {
        final result = await emailService.sendAiAlert(
          toEmail: email,
          tenantId: tenantId,
          tenantName: tenantName,
          severity: 'info',
          alertType: 'test_alert',
          title: 'Test Alert',
          message: 'This is a test alert from Yaimbo AI Assistant. '
              'If you received this email, your alert notifications are working correctly.',
          triggerData: {
            'triggered_by': 'manual_test',
            'timestamp': DateTime.now().toIso8601String(),
          },
        );
        results[email] = result.success;
      }

      // Also send to super-admin if configured
      if (config.includeSuperAdmin) {
        final superAdminEmail = await redisService.get('fh:account:email');
        if (superAdminEmail != null && !recipients.contains(superAdminEmail)) {
          final result = await emailService.sendAiAlert(
            toEmail: superAdminEmail,
            tenantId: tenantId,
            tenantName: tenantName,
            severity: 'info',
            alertType: 'test_alert',
            title: 'Test Alert (Super-Admin CC)',
            message: 'This is a test alert from Yaimbo AI Assistant for tenant "$tenantName". '
                'You received this because "Include Super-Admin" is enabled.',
            triggerData: {
              'triggered_by': 'manual_test',
              'timestamp': DateTime.now().toIso8601String(),
            },
          );
          results['$superAdminEmail (super-admin)'] = result.success;
        }
      }

      // Record in history
      await alertService.addToHistory(
        tenantId,
        AlertHistoryEntry(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          ruleId: 'test',
          ruleName: 'Test Alert',
          severity: AlertSeverity.info,
          message: 'Test alert sent manually',
          recipients: recipients,
          sentAt: DateTime.now().millisecondsSinceEpoch,
          triggerData: {'results': results},
        ),
      );

      final allSucceeded = results.values.every((v) => v);

      return Response.ok(
        jsonEncode({
          'success': allSucceeded,
          'results': results,
          'message': allSucceeded
              ? 'Test alerts sent successfully to all recipients'
              : 'Some test alerts failed to send',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'test_alert_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/alerts/history
  /// Get alert history
  Future<Response> getHistory(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    try {
      final params = request.url.queryParameters;
      final limit = int.tryParse(params['limit'] ?? '100') ?? 100;
      final offset = int.tryParse(params['offset'] ?? '0') ?? 0;

      final history = await alertService.getHistory(
        tenantId,
        limit: limit,
        offset: offset,
      );

      return Response.ok(
        jsonEncode({
          'history': history.map((h) => h.toJson()).toList(),
          'limit': limit,
          'offset': offset,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'get_history_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// GET /api/tenants/{id}/ai-assistant/alerts/recipients
  /// Get alert recipients
  Future<Response> getRecipients(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    try {
      final recipients = await alertService.getRecipients(tenantId);

      return Response.ok(
        jsonEncode({'recipients': recipients}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'get_recipients_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// PUT /api/tenants/{id}/ai-assistant/alerts/recipients
  /// Update alert recipients
  Future<Response> updateRecipients(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final recipients = (json['recipients'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [];

      // Validate email addresses
      final emailRegex = RegExp(r'^[\w\-\.]+@[\w\-\.]+\.\w+$');
      final invalidEmails = recipients.where((e) => !emailRegex.hasMatch(e)).toList();
      if (invalidEmails.isNotEmpty) {
        return Response(400,
            body: jsonEncode({
              'error': 'invalid_emails',
              'message': 'Invalid email addresses: ${invalidEmails.join(", ")}',
            }),
            headers: {'content-type': 'application/json'});
      }

      await alertService.setRecipients(tenantId, recipients);

      return Response.ok(
        jsonEncode({'success': true, 'recipients': recipients}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'update_recipients_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/alerts/rules/{ruleId}/toggle
  /// Toggle a rule's enabled state
  Future<Response> toggleRule(
      Request request, String tenantId, String ruleId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check write access
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final toggled = await alertService.toggleRule(tenantId, ruleId);

      if (toggled == null) {
        return Response(404,
            body: jsonEncode({
              'error': 'rule_not_found',
              'message': 'Alert rule not found: $ruleId',
            }),
            headers: {'content-type': 'application/json'});
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'rule': toggled.toJson(),
          'enabled': toggled.enabled,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'toggle_rule_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }

  /// POST /api/tenants/{id}/ai-assistant/alerts/seed-defaults
  /// Seed default alert rules (super-admin only)
  Future<Response> seedDefaults(Request request, String tenantId) async {
    final check = await _checkAlertAccess(request, tenantId);
    if (check != null) return check;

    // Check super-admin for seeding
    final superCheck = checkSuperAdmin(request);
    if (superCheck != null) return superCheck;

    try {
      await alertService.seedDefaultRules(tenantId);
      final rules = await alertService.getRules(tenantId);

      return Response.ok(
        jsonEncode({
          'success': true,
          'rules_count': rules.length,
          'rules': rules.map((r) => r.toJson()).toList(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(500,
          body: jsonEncode({
            'error': 'seed_defaults_failed',
            'message': e.toString(),
          }),
          headers: {'content-type': 'application/json'});
    }
  }
}
