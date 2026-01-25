import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import 'auth_service.dart';
import 'handlers/auth_handlers.dart';
import 'handlers/tenant_handlers.dart';
import 'handlers/domain_handlers.dart';
import 'handlers/route_handlers.dart';
import 'handlers/config_handlers.dart';
import 'handlers/metrics_handlers.dart';
import 'handlers/websocket_handlers.dart';
import 'handlers/geoip_handlers.dart';
import 'handlers/user_handlers.dart';
import 'handlers/bot_protection_handlers.dart';
import 'handlers/whitelist_handlers.dart';
import 'handlers/crs_handlers.dart';
import 'handlers/dos_handlers.dart';
import 'handlers/trust_handlers.dart';
import 'handlers/setup_handlers.dart';
import 'handlers/tls_handlers.dart';
import 'handlers/dns_handlers.dart';
import 'handlers/license_handlers.dart';
import 'handlers/invite_handlers.dart';
import 'handlers/access_handlers.dart';
import 'handlers/version_handlers.dart';
import 'handlers/billing_handlers.dart';
import 'handlers/notification_handlers.dart';
import 'handlers/ai_assistant_handlers.dart';
import 'handlers/ai_alert_handlers.dart';
import 'services/ai_alert_service.dart';
import 'middleware/cors_middleware.dart';
import 'services/ai_assistant_service.dart';
import 'services/ai_documentation_loader.dart';
import 'services/proactive_monitor_service.dart';
import 'services/license_service.dart';
import 'services/license_fetch_service.dart';
import 'services/phone_home_service.dart';
import 'services/license_scheduler.dart';
import 'services/initialization_service.dart';
import 'services/yaimbo_auth_service.dart';
import 'services/yaimbo_email_service.dart';
import 'services/access_service.dart';
import 'middleware/auth_middleware.dart';
import 'middleware/rate_limit_middleware.dart';
import 'redis_service.dart';
import 'services/metrics_stream_service.dart';
import 'services/quota_service.dart';
import 'services/quota_alert_service.dart';
import 'services/billing_service.dart';
import 'services/ai_alert_monitor.dart';

class ServerConfig {
  final String redisUrl;
  final int port;
  final bool devMode;
  final String? corsOrigin;
  final bool autoOpen;

  ServerConfig({
    required this.redisUrl,
    required this.port,
    this.devMode = false,
    this.corsOrigin,
    this.autoOpen = false,
  });
}

/// Version from FH_VERSION environment variable (set during Docker build)
/// Falls back to 'dev' for local development
final String appVersion = Platform.environment['FH_VERSION'] ?? 'dev';

Future<void> startServer(ServerConfig config) async {
  // Initialize services
  final redisService = RedisService(config.redisUrl);
  await redisService.connect();
  // ignore: avoid_print
  print('Connected to Redis');

  // Create initialization service for first-run setup
  final initService = InitializationService(redisService: redisService);

  // Seed custom WAF rules on startup (idempotent - only seeds missing rules)
  // This ensures new custom rules are available on existing installations
  await initService.seedCustomWafRules();

  final authService = AuthService(
    redisService: redisService,
  );

  // Create license service first (needed by yaimbo auth)
  final licenseService = LicenseService(redisService: redisService);

  // Create yaimbo auth service for portal authentication
  final yaimboAuthService = YaimboAuthService(
    redisService: redisService,
    licenseService: licenseService,
  );

  // Create yaimbo email service for email relay via portal
  final yaimboEmailService = YaimboEmailService(
    redisService: redisService,
    authService: yaimboAuthService,
    licenseService: licenseService,
  );

  // Create access service for instance access list management
  final accessService = AccessService(redisService: redisService);

  // Create setup handlers (for first-run web setup)
  final setupHandlers = SetupHandlers(
    initService: initService,
    redisService: redisService,
    authService: authService,
    yaimboAuthService: yaimboAuthService,
    accessService: accessService,
  );

  final quotaService = QuotaService(redisService: redisService);

  // Create license fetch service for portal auto-fetch
  final licenseFetchService = LicenseFetchService(
    redisService: redisService,
    licenseService: licenseService,
  );

  // Create phone-home service for usage analytics
  final phoneHomeService = PhoneHomeService(
    redisService: redisService,
    licenseService: licenseService,
  );

  // Create license scheduler for background expiry checks, auto-fetch, and phone-home
  final licenseScheduler = LicenseScheduler(
    redisService: redisService,
    licenseService: licenseService,
    licenseFetchService: licenseFetchService,
    phoneHomeService: phoneHomeService,
    yaimboEmailService: yaimboEmailService,
  );

  // Create handlers
  final authHandlers = AuthHandlers(
    authService: authService,
    licenseService: licenseService,
    yaimboAuthService: yaimboAuthService,
    accessService: accessService,
  );
  final tenantHandlers = TenantHandlers(
    redisService: redisService,
    authService: authService,
    licenseService: licenseService,
    yaimboEmailService: yaimboEmailService,
  );
  final domainHandlers = DomainHandlers(
    redisService: redisService,
    authService: authService,
    quotaService: quotaService,
    licenseService: licenseService,
  );
  final routeHandlers = RouteHandlers(
    redisService: redisService,
    authService: authService,
    quotaService: quotaService,
    licenseService: licenseService,
  );
  final configHandlers = ConfigHandlers(
    redisService: redisService,
    authService: authService,
    quotaService: quotaService,
    licenseService: licenseService,
  );
  final metricsHandlers = MetricsHandlers(
    redisService: redisService,
    authService: authService,
  );
  final geoipHandlers = GeoIpHandlers(
    redisService: redisService,
    authService: authService,
  );
  final userHandlers = UserHandlers(
    redisService: redisService,
    authService: authService,
  );
  final botProtectionHandlers = BotProtectionHandlers(
    redisService: redisService,
    authService: authService,
  );
  final whitelistHandlers = WhitelistHandlers(
    redisService: redisService,
    authService: authService,
  );
  final crsHandlers = CrsHandlers(
    redisService: redisService,
    authService: authService,
  );
  final dosHandlers = DosHandlers(
    redisService: redisService,
    authService: authService,
  );
  final trustHandlers = TrustHandlers(
    redisService: redisService,
    authService: authService,
  );
  final tlsHandlers = TlsHandlers(
    redisService: redisService,
    authService: authService,
  );
  final dnsHandlers = DnsHandlers(
    redisService: redisService,
    authService: authService,
  );
  final licenseHandlers = LicenseHandlers(
    redisService: redisService,
    licenseService: licenseService,
    licenseFetchService: licenseFetchService,
    phoneHomeService: phoneHomeService,
  );
  final inviteHandlers = InviteHandlers(
    redisService: redisService,
    authService: authService,
    yaimboEmailService: yaimboEmailService,
  );
  final accessHandlers = AccessHandlers(
    redisService: redisService,
    accessService: accessService,
    licenseService: licenseService,
  );
  final versionHandlers = VersionHandlers(
    redisService: redisService,
  );
  final billingService = BillingService(redisService: redisService);
  final billingHandlers = BillingHandlers(
    redisService: redisService,
    billingService: billingService,
    emailService: yaimboEmailService,
  );
  final notificationHandlers = NotificationHandlers(
    redisService: redisService,
  );

  // Initialize AI documentation loader (loads .md files into memory)
  await AiDocumentationLoader.initialize();

  // Load API key from Redis first, fall back to env var
  final redisApiKey = await redisService.get('fh:config:ai:api_key');
  final envApiKey = Platform.environment['CLAUDE_API_KEY'];
  final claudeApiKey = (redisApiKey?.isNotEmpty == true) ? redisApiKey : envApiKey;

  // Create AI assistant service
  final aiService = AiAssistantService(
    redis: redisService,
    claudeApiKey: claudeApiKey,
  );

  // Create AI Alert service and handlers
  final aiAlertService = AiAlertService(redis: redisService);

  final proactiveMonitorService = ProactiveMonitorService(
    redis: redisService,
    claudeApiKey: claudeApiKey,
    alertService: aiAlertService,
    emailService: yaimboEmailService,
  );

  // Create AI Alert Monitor for real-time checks (every 5 minutes)
  final aiAlertMonitor = AiAlertMonitor(
    redis: redisService,
    alertService: aiAlertService,
    emailService: yaimboEmailService,
  );

  final aiAssistantHandlers = AiAssistantHandlers(
    redisService: redisService,
    authService: authService,
    aiService: aiService,
    licenseService: licenseService,
    proactiveService: proactiveMonitorService,
  );

  final aiAlertHandlers = AiAlertHandlers(
    redisService: redisService,
    authService: authService,
    alertService: aiAlertService,
    licenseService: licenseService,
    emailService: yaimboEmailService,
  );

  // Initialize GeoIP state (reset stale loading states from crashed sessions)
  await geoipHandlers.initialize();

  // Initialize CRS state (reset stale loading states from crashed sessions)
  await crsHandlers.initialize();

  // Create real-time metrics streaming service
  final metricsStreamService = MetricsStreamService(
    redisService: redisService,
    authService: authService,
  );

  // Create quota alert service for usage monitoring and email alerts
  // Note: Only active for Agency tier licenses
  final quotaAlertService = QuotaAlertService(
    redisService: redisService,
    emailService: yaimboEmailService,
    billingService: billingService,
    licenseService: licenseService,
  );

  // Create rate limiter for public endpoints
  final rateLimiter = RateLimiter();

  final websocketHandlers = WebSocketHandlers(
    metricsStreamService: metricsStreamService,
    authService: authService,
  );

  // Build API router
  final apiRouter = Router();

  // Auth routes (no auth required)
  apiRouter.post('/api/auth/login', authHandlers.login);
  apiRouter.post('/api/auth/logout', authHandlers.logout);
  apiRouter.get('/api/auth/session', authHandlers.getSession);

  // Invite validation (no auth required - this is the login mechanism for invites)
  apiRouter.post('/api/auth/invite/validate', inviteHandlers.validateInvite);

  // Set password (validates JWT internally - part of invite flow)
  apiRouter.post('/api/auth/set-password', inviteHandlers.setPassword);

  // Health/status routes (no auth required)
  Future<Response> healthHandler(Request request) async {
    return Response.ok(
      '{"status":"ok","version":"$appVersion","redis":${redisService.isConnected}}',
      headers: {'content-type': 'application/json'},
    );
  }
  apiRouter.get('/api/status', healthHandler);
  apiRouter.get('/api/health', healthHandler);

  // Setup routes (no auth required, but only work before initialization)
  apiRouter.get('/api/setup/status', setupHandlers.getStatus);
  apiRouter.post('/api/setup/password', setupHandlers.setPassword);
  apiRouter.post('/api/setup/tenant', setupHandlers.createTenant);
  apiRouter.post('/api/setup/complete', setupHandlers.complete);
  // New yaimbo auth setup routes
  apiRouter.post('/api/setup/login', setupHandlers.yaimboLogin);
  apiRouter.post('/api/setup/register', setupHandlers.yaimboRegister);
  apiRouter.post('/api/setup/check-verification', setupHandlers.checkVerification);
  apiRouter.post('/api/setup/resend-verification', setupHandlers.resendVerification);
  // TLS setup routes (no auth, only during setup)
  apiRouter.get('/api/setup/server-ip', setupHandlers.getServerIp);
  apiRouter.post('/api/setup/dns-check', setupHandlers.checkDns);
  apiRouter.post('/api/setup/tls', setupHandlers.requestTlsCertificate);
  apiRouter.get('/api/setup/tls/status', setupHandlers.getTlsStatus);

  // WebSocket route for real-time metrics (auth handled in WebSocket handler)
  apiRouter.get('/api/ws/metrics', websocketHandlers.createHandler());

  // Protected routes - wrapped with auth middleware
  final protectedRouter = Router();

  // Tenant routes
  protectedRouter.get('/api/tenants', tenantHandlers.list);
  protectedRouter.post('/api/tenants', tenantHandlers.create);
  protectedRouter.get('/api/tenants/<id>', tenantHandlers.get);
  protectedRouter.put('/api/tenants/<id>', tenantHandlers.update);
  protectedRouter.delete('/api/tenants/<id>', tenantHandlers.delete);
  protectedRouter.put('/api/tenants/<id>/password', tenantHandlers.updatePassword);
  protectedRouter.get('/api/tenants/<id>/profile', tenantHandlers.getProfile);
  protectedRouter.put('/api/tenants/<id>/profile', tenantHandlers.updateProfile);
  protectedRouter.put('/api/tenants/<id>/password/change', tenantHandlers.changePassword);
  protectedRouter.put('/api/tenants/<id>/status', tenantHandlers.updateStatus);
  protectedRouter.put('/api/tenants/<id>/enabled', tenantHandlers.updateEnabled);

  // Tenant invitation routes (super-admin only)
  protectedRouter.post('/api/tenants/<id>/invite', inviteHandlers.sendInvite);
  protectedRouter.get('/api/tenants/<id>/invite/status', inviteHandlers.getInviteStatus);

  // Domain routes
  protectedRouter.get('/api/domains', domainHandlers.list);
  protectedRouter.post('/api/domains', domainHandlers.create);
  protectedRouter.get('/api/domains/<domain>', domainHandlers.get);
  protectedRouter.delete('/api/domains/<domain>', domainHandlers.delete);
  protectedRouter.post('/api/domains/<domain>/verify', domainHandlers.initiateVerify);
  protectedRouter.get('/api/domains/<domain>/verify/status', domainHandlers.checkVerifyStatus);
  protectedRouter.post('/api/domains/<domain>/transfer', domainHandlers.transfer);

  // TLS routes (per-domain)
  protectedRouter.get('/api/domains/<domain>/tls', tlsHandlers.getConfig);
  protectedRouter.put('/api/domains/<domain>/tls', tlsHandlers.updateConfig);
  protectedRouter.delete('/api/domains/<domain>/tls', tlsHandlers.removeConfig);
  protectedRouter.post('/api/domains/<domain>/tls/upload', tlsHandlers.uploadCertificate);
  protectedRouter.post('/api/domains/<domain>/tls/acme', tlsHandlers.requestAcmeCertificate);
  protectedRouter.get('/api/domains/<domain>/tls/status', tlsHandlers.getStatus);
  protectedRouter.post('/api/domains/<domain>/tls/renew', tlsHandlers.renewCertificate);
  protectedRouter.get('/api/tls/summary', tlsHandlers.getSummary);

  // DNS verification routes (for ACME pre-validation)
  protectedRouter.get('/api/domains/<domain>/dns/check', dnsHandlers.checkDns);
  protectedRouter.get('/api/domains/<domain>/dns/instructions', dnsHandlers.getInstructions);
  protectedRouter.get('/api/dns/server-ip', dnsHandlers.getServerIp);

  // Route routes
  protectedRouter.get('/api/tenants/<id>/routes', routeHandlers.list);
  protectedRouter.post('/api/tenants/<id>/routes', routeHandlers.create);
  protectedRouter.get('/api/tenants/<id>/routes/health', routeHandlers.getAllRoutesHealth);
  protectedRouter.post('/api/tenants/<id>/routes/reorder', routeHandlers.reorder);
  protectedRouter.get('/api/tenants/<id>/routes/<rid>', routeHandlers.get);
  protectedRouter.get('/api/tenants/<id>/routes/<rid>/health', routeHandlers.getRouteHealth);
  protectedRouter.put('/api/tenants/<id>/routes/<rid>', routeHandlers.update);
  protectedRouter.delete('/api/tenants/<id>/routes/<rid>', routeHandlers.delete);

  // Global defaults routes (super-admin only)
  protectedRouter.get('/api/config/defaults', configHandlers.getGlobalConfigDefaults);
  protectedRouter.put('/api/config/defaults', configHandlers.updateGlobalConfigDefaults);

  // Global DoS defaults routes (super-admin only)
  protectedRouter.get('/api/config/dos-defaults', configHandlers.getGlobalDosDefaults);
  protectedRouter.put('/api/config/dos-defaults', configHandlers.updateGlobalDosDefaults);

  // Quota presets routes (super-admin only)
  protectedRouter.get('/api/config/quota-presets', configHandlers.getQuotaPresets);
  protectedRouter.put('/api/config/quota-presets', configHandlers.updateQuotaPresets);

  // Admin API key routes (super-admin only)
  protectedRouter.get('/api/admin/apikeys', configHandlers.listAdminApiKeys);
  protectedRouter.post('/api/admin/apikeys', configHandlers.createAdminApiKey);
  protectedRouter.delete('/api/admin/apikeys/<kid>', configHandlers.deleteAdminApiKey);

  // Admin profile routes (super-admin only)
  protectedRouter.get('/api/admin/profile', authHandlers.getAdminProfile);
  protectedRouter.put('/api/admin/profile', authHandlers.updateAdminProfile);
  protectedRouter.put('/api/admin/password', authHandlers.updateAdminPassword);

  // Instance access list routes (super-admin only)
  protectedRouter.get('/api/admin/access', accessHandlers.listUsers);
  protectedRouter.post('/api/admin/access', accessHandlers.addUser);
  protectedRouter.delete('/api/admin/access/<customerId>', accessHandlers.removeUser);
  protectedRouter.get('/api/admin/access/lookup', accessHandlers.lookupUser);

  // License routes (super-admin only)
  protectedRouter.get('/api/admin/license', licenseHandlers.getLicense);
  protectedRouter.put('/api/admin/license', licenseHandlers.uploadLicense);
  protectedRouter.delete('/api/admin/license', licenseHandlers.removeLicense);
  protectedRouter.get('/api/admin/license/public-key', licenseHandlers.getPublicKeyEndpoint);
  protectedRouter.post('/api/admin/license/activate', licenseHandlers.activateLicense);
  protectedRouter.post('/api/admin/license/lookup', licenseHandlers.lookupByEmail);
  protectedRouter.post('/api/admin/license/lookup-linked', licenseHandlers.lookupLinked);
  protectedRouter.post('/api/admin/license/refresh', licenseHandlers.refreshLicense);
  protectedRouter.post('/api/admin/license/release', licenseHandlers.releaseLicenseFromInstance);
  protectedRouter.get('/api/admin/license/portal-email', licenseHandlers.getPortalEmail);
  protectedRouter.get('/api/admin/phone-home', licenseHandlers.getPhoneHomeSettings);
  protectedRouter.put('/api/admin/phone-home', licenseHandlers.updatePhoneHomeSettings);
  protectedRouter.post('/api/admin/phone-home/report', licenseHandlers.triggerPhoneHomeReport);

  // Version check routes (super-admin only)
  protectedRouter.get('/api/admin/version-check', versionHandlers.checkVersion);
  protectedRouter.post('/api/admin/version-check/dismiss', versionHandlers.dismissUpdate);
  protectedRouter.get('/api/admin/version-check/dismissed', versionHandlers.getDismissedVersion);

  // Billing report routes (super-admin only)
  protectedRouter.get('/api/billing/tenants', billingHandlers.listTenants);
  protectedRouter.get('/api/billing/tenants/<tenantId>', billingHandlers.getTenant);
  protectedRouter.get('/api/billing/export', billingHandlers.export);

  // Notification routes (super-admin only)
  protectedRouter.get('/api/notifications', notificationHandlers.listNotifications);
  protectedRouter.get('/api/notifications/unread-count', notificationHandlers.getUnreadCount);
  protectedRouter.put('/api/notifications/read-all', notificationHandlers.markAllAsRead);
  protectedRouter.put('/api/notifications/<id>/read', notificationHandlers.markAsRead);
  protectedRouter.delete('/api/notifications/<id>', notificationHandlers.deleteNotification);

  // GeoIP routes (super-admin only)
  protectedRouter.get('/api/geoip/settings', geoipHandlers.getSettings);
  protectedRouter.put('/api/geoip/settings', geoipHandlers.updateSettings);
  protectedRouter.get('/api/geoip/status', geoipHandlers.getStatus);
  protectedRouter.get('/api/geoip/progress', geoipHandlers.getProgress);
  protectedRouter.post('/api/geoip/download', geoipHandlers.downloadDatabases);
  protectedRouter.post('/api/geoip/load', geoipHandlers.loadDatabases);
  protectedRouter.get('/api/geoip/lookup/<ip>', geoipHandlers.lookupIp);

  // Config routes (per-tenant)
  protectedRouter.get('/api/tenants/<id>/config', configHandlers.getConfig);
  protectedRouter.put('/api/tenants/<id>/config', configHandlers.updateConfig);
  protectedRouter.get('/api/tenants/<id>/quota', configHandlers.getQuota);
  protectedRouter.put('/api/tenants/<id>/quota', configHandlers.updateQuota);
  protectedRouter.put('/api/tenants/<id>/quota/self-service', configHandlers.updateQuotaSelfService);
  protectedRouter.get('/api/tenants/<id>/metadata', configHandlers.getMetadata);
  protectedRouter.put('/api/tenants/<id>/metadata', configHandlers.updateMetadata);
  protectedRouter.get('/api/tenants/<id>/apikeys', configHandlers.listApiKeys);
  protectedRouter.post('/api/tenants/<id>/apikeys', configHandlers.createApiKey);
  protectedRouter.delete('/api/tenants/<id>/apikeys/<kid>', configHandlers.deleteApiKey);
  protectedRouter.get('/api/tenants/<id>/audit', configHandlers.getAuditLog);

  // User management routes (tenant-admin only)
  protectedRouter.get('/api/tenants/<id>/users', userHandlers.listUsers);
  protectedRouter.post('/api/tenants/<id>/users', userHandlers.createUser);
  protectedRouter.get('/api/tenants/<id>/users/<uid>', userHandlers.getUser);
  protectedRouter.put('/api/tenants/<id>/users/<uid>', userHandlers.updateUser);
  protectedRouter.delete('/api/tenants/<id>/users/<uid>', userHandlers.deleteUser);
  protectedRouter.put('/api/tenants/<id>/users/<uid>/password', userHandlers.updateUserPassword);
  protectedRouter.put('/api/tenants/<id>/users/<uid>/enabled', userHandlers.updateUserEnabled);

  // Metrics routes
  protectedRouter.get('/api/tenants/<id>/metrics/summary', metricsHandlers.getSummary);
  protectedRouter.get('/api/tenants/<id>/metrics/timeseries', metricsHandlers.getTimeSeries);
  protectedRouter.get('/api/tenants/<id>/metrics/routes', metricsHandlers.getRouteMetrics);
  protectedRouter.get('/api/tenants/<id>/metrics/errors', metricsHandlers.getErrors);
  protectedRouter.get('/api/tenants/<id>/metrics/connections', metricsHandlers.getConnections);
  protectedRouter.get('/api/tenants/<id>/connections/blocked', metricsHandlers.getBlockedIps);
  protectedRouter.post('/api/tenants/<id>/connections/<ip>/block', metricsHandlers.blockIp);
  protectedRouter.delete('/api/tenants/<id>/connections/<ip>/block', metricsHandlers.unblockIp);

  // Permanent block routes
  protectedRouter.get('/api/tenants/<id>/blocks/permanent', metricsHandlers.getPermanentBlocks);
  protectedRouter.post('/api/tenants/<id>/blocks/permanent', metricsHandlers.addPermanentBlock);
  protectedRouter.delete('/api/tenants/<id>/blocks/permanent/<ip>', metricsHandlers.removePermanentBlock);

  protectedRouter.delete('/api/tenants/<id>/metrics', metricsHandlers.deleteMetrics);
  protectedRouter.get('/api/metrics/global', metricsHandlers.getGlobalSummary);
  protectedRouter.get('/api/metrics/instances', metricsHandlers.getInstances);

  // Bot protection routes
  protectedRouter.get('/api/bot-signatures', botProtectionHandlers.getSignatures);
  protectedRouter.get('/api/tenants/<id>/bot-protection', botProtectionHandlers.getConfig);
  protectedRouter.put('/api/tenants/<id>/bot-protection/categories', botProtectionHandlers.updateCategories);
  protectedRouter.put('/api/tenants/<id>/bot-protection/categories/<categoryId>', botProtectionHandlers.updateCategory);
  protectedRouter.post('/api/tenants/<id>/bot-protection/whitelist', botProtectionHandlers.addWhitelist);
  protectedRouter.delete('/api/tenants/<id>/bot-protection/whitelist/<entry|.*>', botProtectionHandlers.removeWhitelist);
  protectedRouter.get('/api/tenants/<id>/bot-protection/recent-blocks', botProtectionHandlers.getRecentBlocks);
  protectedRouter.get('/api/tenants/<id>/metrics/bot-summary', botProtectionHandlers.getBotMetricsSummary);
  protectedRouter.get('/api/tenants/<id>/bot-protection/auto-block', botProtectionHandlers.getAutoBlockConfig);
  protectedRouter.put('/api/tenants/<id>/bot-protection/auto-block', botProtectionHandlers.updateAutoBlockConfig);
  protectedRouter.post('/api/tenants/<id>/bot-protection/auto-block/reset-counts', botProtectionHandlers.resetAutoBlockCounts);

  // Global whitelist routes (per-tenant)
  protectedRouter.get('/api/tenants/<id>/whitelist', whitelistHandlers.getWhitelist);
  protectedRouter.post('/api/tenants/<id>/whitelist', whitelistHandlers.addEntry);
  protectedRouter.delete('/api/tenants/<id>/whitelist/<entry|.*>', whitelistHandlers.removeEntry);
  protectedRouter.put('/api/tenants/<id>/whitelist/<entry|.*>', whitelistHandlers.updateEntry);

  // CRS/WAF routes (global - super-admin only)
  protectedRouter.get('/api/crs/releases', crsHandlers.getReleases);
  protectedRouter.get('/api/crs/settings', crsHandlers.getSettings);
  protectedRouter.get('/api/crs/status', crsHandlers.getStatus);
  protectedRouter.get('/api/crs/progress', crsHandlers.getProgress);
  protectedRouter.post('/api/crs/download', crsHandlers.downloadCrs);
  protectedRouter.post('/api/crs/load', crsHandlers.loadCrs);
  protectedRouter.get('/api/crs/presets', crsHandlers.getPresets);
  protectedRouter.get('/api/crs/performance-stats', crsHandlers.getPerformanceStats);
  protectedRouter.get('/api/crs/backup', crsHandlers.exportBackup);
  protectedRouter.post('/api/crs/restore', crsHandlers.restoreBackup);

  // CRS/WAF routes (per-tenant)
  protectedRouter.get('/api/tenants/<id>/crs', crsHandlers.getTenantConfig);
  protectedRouter.put('/api/tenants/<id>/crs', crsHandlers.updateTenantConfig);
  protectedRouter.put('/api/tenants/<id>/crs/categories/<cat>', crsHandlers.updateCategory);
  protectedRouter.get('/api/tenants/<id>/crs/categories/<cat>/rules', crsHandlers.getCategoryRules);
  protectedRouter.post('/api/tenants/<id>/crs/exclusions', crsHandlers.addExclusion);
  protectedRouter.delete('/api/tenants/<id>/crs/exclusions/<ruleId>', crsHandlers.removeExclusion);
  protectedRouter.post('/api/tenants/<id>/crs/inclusions', crsHandlers.addInclusion);
  protectedRouter.delete('/api/tenants/<id>/crs/inclusions/<ruleId>', crsHandlers.removeInclusion);
  protectedRouter.put('/api/tenants/<id>/crs/categories/<cat>/rules', crsHandlers.bulkUpdateCategoryRules);
  protectedRouter.post('/api/tenants/<id>/crs/categories/<cat>/reset', crsHandlers.resetCategoryToDefaults);
  protectedRouter.post('/api/tenants/<id>/crs/whitelist', crsHandlers.addWhitelist);
  protectedRouter.delete('/api/tenants/<id>/crs/whitelist/<path|.*>', crsHandlers.removeWhitelist);
  protectedRouter.get('/api/tenants/<id>/crs/recent-blocks', crsHandlers.getRecentBlocks);
  protectedRouter.post('/api/tenants/<id>/crs/preset', crsHandlers.applyPreset);
  protectedRouter.delete('/api/tenants/<id>/crs/preset', crsHandlers.clearPreset);
  protectedRouter.post('/api/tenants/<id>/crs/test', crsHandlers.testRules);
  protectedRouter.get('/api/tenants/<id>/metrics/crs-summary', crsHandlers.getCrsMetricsSummary);
  protectedRouter.get('/api/tenants/<id>/crs/auto-block', crsHandlers.getAutoBlockConfig);
  protectedRouter.put('/api/tenants/<id>/crs/auto-block', crsHandlers.updateAutoBlockConfig);
  protectedRouter.post('/api/tenants/<id>/crs/auto-block/reset', crsHandlers.resetAutoBlockCounts);

  // DoS protection routes (per-tenant)
  protectedRouter.get('/api/tenants/<id>/dos', dosHandlers.getConfig);
  protectedRouter.put('/api/tenants/<id>/dos', dosHandlers.updateConfig);
  protectedRouter.get('/api/tenants/<id>/dos/status', dosHandlers.getStatus);
  protectedRouter.get('/api/tenants/<id>/dos/blocks', dosHandlers.getBlocks);
  protectedRouter.post('/api/tenants/<id>/dos/blocks', dosHandlers.blockIp);
  protectedRouter.delete('/api/tenants/<id>/dos/blocks/<ip|.*>', dosHandlers.unblockIp);
  protectedRouter.post('/api/tenants/<id>/dos/reset-counters', dosHandlers.resetCounters);
  protectedRouter.get('/api/tenants/<id>/dos/attacks', dosHandlers.getAttackHistory);
  protectedRouter.get('/api/tenants/<id>/metrics/dos-summary', dosHandlers.getMetricsSummary);

  // Trust system routes (per-tenant)
  protectedRouter.get('/api/tenants/<id>/trust', trustHandlers.getConfig);
  protectedRouter.put('/api/tenants/<id>/trust', trustHandlers.updateConfig);
  protectedRouter.get('/api/tenants/<id>/trust/stats', trustHandlers.getStats);
  protectedRouter.get('/api/tenants/<id>/trust/events', trustHandlers.getEvents);
  protectedRouter.get('/api/tenants/<id>/trust/lookup/<ip|.*>', trustHandlers.lookupIp);
  protectedRouter.post('/api/tenants/<id>/trust/reset/<ip|.*>', trustHandlers.resetIp);
  protectedRouter.post('/api/tenants/<id>/trust/set-level/<ip|.*>', trustHandlers.setLevel);

  // AI Assistant routes (per-tenant, Professional+ tier only)
  protectedRouter.post('/api/tenants/<id>/ai-assistant/analyze', aiAssistantHandlers.analyze);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/analyze/stream', aiAssistantHandlers.analyzeStream);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/apply', aiAssistantHandlers.apply);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/undo', aiAssistantHandlers.undoAction);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/history', aiAssistantHandlers.getHistory);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/settings', aiAssistantHandlers.getSettings);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/settings', aiAssistantHandlers.updateSettings);
  protectedRouter.delete('/api/tenants/<id>/ai-assistant/session', aiAssistantHandlers.clearSession);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/context', aiAssistantHandlers.getContext);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/sessions', aiAssistantHandlers.listSessions);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/sessions/<sessionId>', aiAssistantHandlers.getSession);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/sessions/<sessionId>/actions', aiAssistantHandlers.updateSessionActions);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/proactive/status', aiAssistantHandlers.getProactiveStatus);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/proactive/settings', aiAssistantHandlers.updateProactiveSettings);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/proactive/trigger', aiAssistantHandlers.triggerProactiveAnalysis);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/proactive/history', aiAssistantHandlers.getProactiveHistory);
  protectedRouter.get('/api/ai-assistant/status', aiAssistantHandlers.getStatus);
  // Phase 3: Usage & Cost Tracking
  protectedRouter.get('/api/tenants/<id>/ai-assistant/usage', aiAssistantHandlers.getUsageStats);
  protectedRouter.get('/api/ai-assistant/usage/global', aiAssistantHandlers.getGlobalUsageStats);
  // Phase 4: Model Routing
  protectedRouter.get('/api/tenants/<id>/ai-assistant/model-routing', aiAssistantHandlers.getModelRouting);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/model-routing', aiAssistantHandlers.updateModelRouting);
  // Phase 4: Feedback Learning
  protectedRouter.post('/api/tenants/<id>/ai-assistant/feedback', aiAssistantHandlers.recordFeedback);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/feedback/stats', aiAssistantHandlers.getFeedbackStats);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/feedback/recent', aiAssistantHandlers.getRecentFeedback);
  protectedRouter.get('/api/ai-assistant/feedback/global', aiAssistantHandlers.getGlobalFeedbackStats);
  // Admin AI settings routes (super-admin only)
  protectedRouter.get('/api/admin/ai/settings', aiAssistantHandlers.getAiAdminSettings);
  protectedRouter.put('/api/admin/ai/settings', aiAssistantHandlers.updateAiAdminSettings);

  // AI Assistant Alert routes (Professional+ tier)
  protectedRouter.get('/api/tenants/<id>/ai-assistant/alerts', aiAlertHandlers.getAlerts);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/alerts/config', aiAlertHandlers.updateConfig);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/alerts/rules', aiAlertHandlers.listRules);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/alerts/rules', aiAlertHandlers.createRule);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/alerts/rules/<ruleId>', aiAlertHandlers.updateRule);
  protectedRouter.delete('/api/tenants/<id>/ai-assistant/alerts/rules/<ruleId>', aiAlertHandlers.deleteRule);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/alerts/rules/<ruleId>/toggle', aiAlertHandlers.toggleRule);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/alerts/test', aiAlertHandlers.sendTestAlert);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/alerts/history', aiAlertHandlers.getHistory);
  protectedRouter.get('/api/tenants/<id>/ai-assistant/alerts/recipients', aiAlertHandlers.getRecipients);
  protectedRouter.put('/api/tenants/<id>/ai-assistant/alerts/recipients', aiAlertHandlers.updateRecipients);
  protectedRouter.post('/api/tenants/<id>/ai-assistant/alerts/seed-defaults', aiAlertHandlers.seedDefaults);

  // Billing routes (super-admin + Agency tier only)
  protectedRouter.get('/api/billing/config', billingHandlers.getConfig);
  protectedRouter.put('/api/billing/config', billingHandlers.updateConfig);
  protectedRouter.get('/api/billing/invoice-config', billingHandlers.getInvoiceConfig);
  protectedRouter.put('/api/billing/invoice-config', billingHandlers.updateInvoiceConfig);
  protectedRouter.get('/api/billing/presets', billingHandlers.getPresets);
  protectedRouter.put('/api/billing/presets', billingHandlers.updatePresets);
  protectedRouter.get('/api/billing/tenants', billingHandlers.listTenants);
  protectedRouter.get('/api/billing/tenants/<id>', billingHandlers.getTenant);
  protectedRouter.post('/api/billing/calculate', billingHandlers.calculate);
  protectedRouter.get('/api/billing/export', billingHandlers.export);
  protectedRouter.get('/api/billing/history', billingHandlers.getHistory);
  protectedRouter.post('/api/billing/archive', billingHandlers.archiveMonth);
  protectedRouter.get('/api/billing/history/<period>', billingHandlers.getArchivedMonth);
  protectedRouter.get('/api/billing/trends/<tenantId>', billingHandlers.getUsageTrends);
  protectedRouter.post('/api/billing/tenants/<id>/send-invoice', billingHandlers.sendInvoice);
  protectedRouter.post('/api/billing/send-all-invoices', billingHandlers.sendAllInvoices);

  // Create auth middleware
  final authMiddleware = createAuthMiddleware(authService, licenseService: licenseService);

  // Build the pipeline
  final corsMiddleware = createCorsMiddleware(
    devMode: config.devMode,
    corsOrigin: config.corsOrigin,
  );

  // Serve static files from Flutter web build
  // Check both 'web' (Docker) and 'build/web' (local dev) paths
  Handler staticHandler;
  String? webPath;
  // Check build/web first (local dev), then web (Docker production)
  // In local dev, web/ is the source folder with unprocessed index.html
  // In Docker, web/ contains the built output (copied from build/web)
  if (Directory('build/web').existsSync()) {
    webPath = 'build/web'; // Local dev: files at build/web
  } else if (Directory('web').existsSync()) {
    webPath = 'web'; // Docker: files at /app/web
  }

  // SPA fallback handler - serves index.html for non-API routes (Flutter routing)
  Handler spaFallbackHandler;

  if (webPath != null) {
    staticHandler = createStaticHandler(
      webPath,
      defaultDocument: 'index.html',
    );
    // SPA fallback: serve index.html for SPA routes, handle asset path mismatches
    final indexPath = '$webPath/index.html';

    // Static file extensions that should never serve index.html
    const staticExtensions = [
      '.js',
      '.css',
      '.png',
      '.jpg',
      '.jpeg',
      '.gif',
      '.ico',
      '.svg',
      '.woff',
      '.woff2',
      '.ttf',
      '.json',
      '.map',
      '.wasm',
    ];

    // Content type mapping for static files
    String getContentType(String filename) {
      if (filename.endsWith('.js')) return 'application/javascript';
      if (filename.endsWith('.css')) return 'text/css';
      if (filename.endsWith('.json')) return 'application/json';
      if (filename.endsWith('.png')) return 'image/png';
      if (filename.endsWith('.jpg') || filename.endsWith('.jpeg')) {
        return 'image/jpeg';
      }
      if (filename.endsWith('.gif')) return 'image/gif';
      if (filename.endsWith('.ico')) return 'image/x-icon';
      if (filename.endsWith('.svg')) return 'image/svg+xml';
      if (filename.endsWith('.woff')) return 'font/woff';
      if (filename.endsWith('.woff2')) return 'font/woff2';
      if (filename.endsWith('.ttf')) return 'font/ttf';
      if (filename.endsWith('.map')) return 'application/json';
      if (filename.endsWith('.wasm')) return 'application/wasm';
      return 'application/octet-stream';
    }

    spaFallbackHandler = (Request request) {
      final path = request.url.path;

      // Don't catch API routes
      if (path.startsWith('api/')) {
        return Response.notFound('Not found');
      }

      // For static file requests, try serving from web root
      // This handles base-href mismatch (e.g., /invite/flutter_bootstrap.js -> /flutter_bootstrap.js)
      final isStaticFile = staticExtensions.any((ext) => path.endsWith(ext));
      if (isStaticFile) {
        // Extract just the filename and try to serve from root
        final filename = path.split('/').last;
        final rootFile = File('$webPath/$filename');
        if (rootFile.existsSync()) {
          return Response.ok(
            rootFile.readAsBytesSync(),
            headers: {'content-type': getContentType(filename)},
          );
        }
        // If not at root, try the full path under webPath (for assets/ subdirectory etc.)
        final fullPathFile = File('$webPath/$path');
        if (fullPathFile.existsSync()) {
          return Response.ok(
            fullPathFile.readAsBytesSync(),
            headers: {'content-type': getContentType(filename)},
          );
        }
        return Response.notFound('Static file not found: $path');
      }

      // Serve index.html for SPA routes (invite, login, dashboard, etc.)
      final indexFile = File(indexPath);
      if (indexFile.existsSync()) {
        return Response.ok(
          indexFile.readAsBytesSync(),
          headers: {'content-type': 'text/html'},
        );
      }
      return Response.notFound('index.html not found');
    };
  } else {
    // Web build not found
    staticHandler = (Request request) => Response.ok(
          'Flutter web build not found. Run: flutter build web',
          headers: {'content-type': 'text/plain'},
        );
    spaFallbackHandler = staticHandler;
  }

  // Create rate limiting middleware for public endpoints
  final rateLimitMiddleware = createRateLimitMiddleware(rateLimiter);

  // Cascade: API routes first, then static files, then SPA fallback, then protected API
  // Order: unprotected API (rate limited) → static files → SPA fallback → protected API
  // SPA fallback serves index.html for Flutter routes like /invite/:token
  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsMiddleware)
      .addHandler(
        Cascade()
            .add(Pipeline().addMiddleware(rateLimitMiddleware).addHandler(apiRouter.call).call)
            .add(staticHandler)
            .add(spaFallbackHandler)
            .add(Pipeline().addMiddleware(authMiddleware).addHandler(protectedRouter.call).call)
            .handler,
      );

  // Start the server
  final server = await shelf_io.serve(
    handler,
    InternetAddress.anyIPv4,
    config.port,
  );

  // ignore: avoid_print
  print('fh-admin $appVersion running on http://localhost:${server.port}');

  // Start background services
  quotaAlertService.start();
  licenseScheduler.start();
  proactiveMonitorService.start(); // AI proactive monitoring (daily)
  aiAlertMonitor.start(); // AI real-time alert checks (every 5 minutes)

  if (config.autoOpen) {
    final url = 'http://localhost:${server.port}';
    if (Platform.isMacOS) {
      await Process.run('open', [url]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [url]);
    } else if (Platform.isWindows) {
      await Process.run('start', [url], runInShell: true);
    }
  }

  // Handle shutdown
  ProcessSignal.sigint.watch().listen((_) async {
    // ignore: avoid_print
    print('\nShutting down...');
    quotaAlertService.stop();
    licenseScheduler.stop();
    proactiveMonitorService.stop();
    aiAlertMonitor.stop();
    rateLimiter.dispose();
    metricsStreamService.dispose();
    await redisService.close();
    await server.close();
    exit(0);
  });
}
