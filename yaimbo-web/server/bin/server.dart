/// Yaimbo License Portal Backend Server
///
/// Usage: dart run bin/server.dart [options]
///   -p, --port          Port to listen on (default: 8090)
///   -h, --host          Host to bind to (default: 0.0.0.0)
///       --dev           Enable development mode with CORS
///       --db-url        PostgreSQL connection URL

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import '../handlers/license_handlers.dart';
import '../handlers/health_handlers.dart';
import '../handlers/auth_handlers.dart';
import '../handlers/webhook_handlers.dart';
import '../handlers/developer_handlers.dart';
import '../handlers/phonehome_handlers.dart';
import '../handlers/checkout_handlers.dart';
import '../handlers/instance_handlers.dart';
import '../handlers/geoip_handlers.dart';
import '../handlers/attack_handlers.dart';
import '../handlers/early_access_handlers.dart';
import '../services/license_generation_service.dart';
import '../services/database_service.dart';
import '../services/stripe_service.dart';
import '../services/email_service.dart';
import '../services/renewal_scheduler.dart';
import '../services/geoip_service.dart';
import '../middleware/cors_middleware.dart';
import '../middleware/rate_limit_middleware.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('port', abbr: 'p', defaultsTo: '8090')
    ..addOption('host', abbr: 'h', defaultsTo: '0.0.0.0')
    ..addOption('db-url', defaultsTo: Platform.environment['DATABASE_URL'])
    ..addFlag('dev', defaultsTo: false);

  final results = parser.parse(args);
  final port = int.parse(results['port'] as String);
  final host = results['host'] as String;
  final isDev = results['dev'] as bool;
  final dbUrl = results['db-url'] as String?;

  // Load keys from environment
  final privateKey = Platform.environment['YAIMBO_LICENSE_PRIVATE_KEY'];
  final publicKey = Platform.environment['YAIMBO_LICENSE_PUBLIC_KEY'];
  final jwtSecret = Platform.environment['JWT_SECRET'] ?? 'dev-secret-change-in-prod';

  if (privateKey == null || publicKey == null) {
    print('ERROR: Missing license signing keys.');
    print('Set YAIMBO_LICENSE_PRIVATE_KEY and YAIMBO_LICENSE_PUBLIC_KEY environment variables.');
    print('Run "dart run bin/generate_keypair.dart" to generate a new keypair.');
    exit(1);
  }

  // Initialize services
  final licenseService = LicenseGenerationService(
    privateKey: privateKey,
    publicKey: publicKey,
  );

  // Database service (optional - can run without DB for testing)
  DatabaseService? db;
  if (dbUrl != null && dbUrl.isNotEmpty) {
    try {
      db = await DatabaseService.connectFromUrl(dbUrl);
      await db.initSchema();
      print('Connected to PostgreSQL database');
    } catch (e) {
      print('WARNING: Failed to connect to database: $e');
      print('Running without database support');
    }
  } else {
    print('WARNING: No DATABASE_URL set, running without database support');
  }

  // Stripe service (optional)
  StripeService? stripe;
  final stripeSecretKey = Platform.environment['STRIPE_SECRET_KEY'];
  final stripeWebhookSecret = Platform.environment['STRIPE_WEBHOOK_SECRET'];
  final stripePublishableKey = Platform.environment['STRIPE_PUBLISHABLE_KEY'];

  if (stripeSecretKey != null && stripeWebhookSecret != null && stripePublishableKey != null) {
    stripe = StripeService(
      secretKey: stripeSecretKey,
      webhookSecret: stripeWebhookSecret,
      publishableKey: stripePublishableKey,
    );
    print('Stripe integration enabled');
  } else {
    print('WARNING: Stripe credentials not set, payment processing disabled');
  }

  // Email service - use SMTP if configured, even in dev mode
  final smtpHost = Platform.environment['SMTP_HOST'];
  SmtpConfig? smtpConfig;
  if (smtpHost != null && smtpHost.isNotEmpty) {
    smtpConfig = SmtpConfig.fromEnv();
    print('SMTP configured: $smtpHost');
  } else if (isDev) {
    print('No SMTP configured, emails will print to console');
  } else {
    print('WARNING: No SMTP configured, emails will not be sent');
  }
  final emailService = EmailService(
    devMode: isDev && smtpConfig == null, // Only console mode if no SMTP
    smtpConfig: smtpConfig,
  );

  // GeoIP service for attack origin geolocation
  final geoipService = GeoIpService();
  // Configure from environment if available
  final maxmindAccountId = Platform.environment['MAXMIND_ACCOUNT_ID'];
  final maxmindLicenseKey = Platform.environment['MAXMIND_LICENSE_KEY'];
  if (maxmindAccountId != null && maxmindLicenseKey != null) {
    geoipService.configure(
      accountId: maxmindAccountId,
      licenseKey: maxmindLicenseKey,
    );
    print('MaxMind GeoIP configured from environment');
    // Auto-download in background if not already loaded
    geoipService.downloadAndLoad().then((_) {
      print('GeoIP database loaded and ready');
    }).catchError((e) {
      print('WARNING: GeoIP database load failed: $e');
    });
  } else {
    print('No MaxMind credentials set, GeoIP will need manual configuration');
  }

  // Create router
  final router = Router();

  // Health check endpoints
  final healthHandlers = HealthHandlers();
  router.get('/health', healthHandlers.health);
  router.get('/api/status', healthHandlers.status);
  router.get('/api/version', healthHandlers.getLatestVersion);

  // Public key endpoint
  router.get('/api/public-key', (Request request) {
    return Response.ok(
      '{"public_key": "$publicKey"}',
      headers: {'content-type': 'application/json'},
    );
  });

  // Stripe publishable key endpoint
  if (stripe != null) {
    final stripeService = stripe; // Shadow for closure
    router.get('/api/stripe/config', (Request request) {
      return Response.ok(
        '{"publishable_key": "${stripeService.getPublishableKey()}"}',
        headers: {'content-type': 'application/json'},
      );
    });
  }

  // Early access signup endpoint (public, no auth required)
  router.post('/api/early-access/signup', (Request request) async {
    return await handleEarlyAccessSignup(request, db, emailService);
  });

  // Auth endpoints (require database)
  if (db != null) {
    // Construct base URL for email verification links
    final baseUrl = Platform.environment['BASE_URL'] ??
        (isDev ? 'http://localhost:3001' : 'http://$host:$port');

    final devPassword = Platform.environment['DEV_PASSWORD'];
    final authHandlers = AuthHandlers(
      db: db,
      emailService: emailService,
      jwtSecret: jwtSecret,
      baseUrl: baseUrl,
      devPassword: devPassword,
      licenseService: licenseService,
    );
    router.post('/api/auth/register', authHandlers.register);
    router.post('/api/auth/login', authHandlers.login);
    router.get('/api/auth/me', authHandlers.me);
    router.delete('/api/auth/me', authHandlers.deleteAccount);
    router.post('/api/auth/refresh', authHandlers.refresh);
    router.post('/api/auth/verify-email', authHandlers.verifyEmail);
    router.post('/api/auth/resend-verification', authHandlers.resendVerification);
    router.post('/api/auth/check-verification', authHandlers.checkVerificationStatus);

    // Instance auth endpoints (for fh-admin)
    router.post('/api/auth/instance-register', authHandlers.instanceRegister);
    router.post('/api/auth/instance-login', authHandlers.instanceLogin);
    router.post('/api/auth/instance-refresh', authHandlers.instanceRefresh);

    // Customer lookup endpoint (for fh-admin access management)
    router.get('/api/customers/lookup', authHandlers.lookupCustomer);

    // Instance email relay endpoint (for fh-admin)
    final instanceHandlers = InstanceHandlers(
      db: db,
      emailService: emailService,
    );
    router.post('/api/instances/<id>/email/send', instanceHandlers.sendEmail);

    // Webhook and checkout endpoints (require database and Stripe)
    CheckoutHandlers? checkoutHandlers;
    if (stripe != null) {
      final webhookHandlers = WebhookHandlers(
        stripe: stripe,
        licenseService: licenseService,
        db: db,
        email: emailService,
      );
      router.post('/api/webhooks/stripe', webhookHandlers.stripeWebhook);

      // Checkout endpoints (require Stripe)
      checkoutHandlers = CheckoutHandlers(
        stripe: stripe,
        db: db,
        baseUrl: baseUrl,
      );
      router.post('/api/stripe/checkout', checkoutHandlers.createCheckout);
      router.get('/api/stripe/checkout/<sessionId>', checkoutHandlers.getCheckoutStatus);
      router.post('/api/stripe/portal', checkoutHandlers.createPortalSession);
    }

    // License API endpoints (require database, stripe optional for upgrade/downgrade/cancel)
    final licenseHandlers = LicenseHandlers(
      licenseService: licenseService,
      db: db,
      stripe: stripe,
      checkoutHandlers: checkoutHandlers,
    );
    router.get('/api/licenses/<id>/download', licenseHandlers.download);
    router.get('/api/licenses/<id>/status', licenseHandlers.status);
    router.post('/api/licenses/<id>/activate', licenseHandlers.activate);
    router.post('/api/licenses/<id>/release', licenseHandlers.release);
    router.post('/api/licenses/verify', licenseHandlers.verify);
    router.post('/api/licenses/lookup', licenseHandlers.lookupByEmail);
    router.post('/api/licenses/<id>/upgrade', licenseHandlers.upgrade);
    router.post('/api/licenses/<id>/downgrade', licenseHandlers.downgrade);
    router.post('/api/licenses/<id>/cancel', licenseHandlers.cancel);

    // Developer dashboard endpoints
    final developerHandlers = DeveloperHandlers(
      db: db,
      licenseService: licenseService,
      emailService: emailService,
    );
    router.get('/api/dev/overview', developerHandlers.overview);
    router.get('/api/dev/licenses', developerHandlers.listLicenses);
    router.get('/api/dev/licenses/<id>', developerHandlers.getLicense);
    router.post('/api/dev/licenses', developerHandlers.generateLicense);
    router.put('/api/dev/licenses/<id>', developerHandlers.updateLicense);
    router.delete('/api/dev/licenses/<id>', developerHandlers.revokeLicense);
    router.post('/api/dev/licenses/<id>/release', developerHandlers.forceReleaseLicense);
    router.get('/api/dev/customers', developerHandlers.listCustomers);
    router.get('/api/dev/customers/<id>', developerHandlers.getCustomer);
    router.get('/api/dev/analytics', developerHandlers.getAnalytics);
    router.get('/api/dev/analytics/<licenseId>', developerHandlers.getLicenseAnalytics);

    // GeoIP management endpoints (developer only)
    final geoipHandlers = GeoIpHandlers(geoip: geoipService, db: db);
    router.get('/api/geoip/settings', geoipHandlers.getSettings);
    router.put('/api/geoip/settings', geoipHandlers.updateSettings);
    router.get('/api/geoip/status', geoipHandlers.getStatus);
    router.post('/api/geoip/download', geoipHandlers.downloadDatabase);
    router.get('/api/geoip/lookup/<ip>', geoipHandlers.lookupIp);

    // Attack dashboard endpoints
    final attackHandlers = AttackHandlers(db: db);
    // Public endpoints (no auth required)
    router.get('/api/public/attacks/map', attackHandlers.publicMap);
    router.get('/api/public/attacks/stats', attackHandlers.publicStats);
    // Developer endpoints (authenticated)
    router.get('/api/dev/attacks/summary', attackHandlers.devSummary);
    router.get('/api/dev/attacks/map', attackHandlers.devMap);
    router.get('/api/dev/attacks/timeline', attackHandlers.devTimeline);
    router.get('/api/dev/attacks/flows', attackHandlers.devFlows);
    router.get('/api/dev/attacks/license/<id>', attackHandlers.devLicenseAttacks);

    // Phone-home endpoints
    final phoneHomeHandlers = PhoneHomeHandlers(
      db: db,
      licenseService: licenseService,
      stripe: stripe,
      geoipService: geoipService,
    );
    router.post('/api/phone-home', phoneHomeHandlers.receiveReport);
    router.get('/api/phone-home/status', phoneHomeHandlers.status);

    // Start renewal notification scheduler (requires db, stripe, and email)
    if (stripe != null) {
      final renewalScheduler = RenewalScheduler(
        db: db,
        stripe: stripe,
        email: emailService,
        baseUrl: baseUrl,
      );
      renewalScheduler.start();
    }
  } else {
    // Limited endpoints when no database
    router.post('/api/licenses/verify', (Request request) async {
      try {
        final body = await request.readAsString();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final licenseKey = data['license_key'] as String?;

        if (licenseKey == null || licenseKey.isEmpty) {
          return Response(400,
            body: '{"error": "license_key is required"}',
            headers: {'content-type': 'application/json'},
          );
        }

        final result = await licenseService.validateLicense(licenseKey);
        return Response.ok(
          jsonEncode(result.toJson()),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        return Response(400,
          body: '{"error": "Invalid request: $e"}',
          headers: {'content-type': 'application/json'},
        );
      }
    });
  }

  // Rate limit configuration for public endpoints
  // Very relaxed limits - only triggers on obvious bot/attack traffic
  // Can be disabled via DISABLE_RATE_LIMIT=true for testing
  final disableRateLimit = Platform.environment['DISABLE_RATE_LIMIT'] == 'true';
  if (disableRateLimit) {
    print('WARNING: Rate limiting DISABLED (DISABLE_RATE_LIMIT=true)');
  }
  final rateLimitTiers = disableRateLimit ? <String, RateLimitTier>{} : {
    'api/auth/login': RateLimiter.loginLimit,           // 50/15min
    'api/auth/instance-login': RateLimiter.loginLimit,  // 50/15min
    'api/auth/register': RateLimiter.registerLimit,     // 20/hour
    'api/auth/instance-register': RateLimiter.registerLimit, // 20/hour
    'api/auth/instance-refresh': RateLimiter.generalLimit,   // 300/min
    'api/auth/verify-email': RateLimiter.generalLimit,       // 300/min
    'api/auth/check-verification': RateLimiter.generalLimit, // 300/min
    'api/licenses/verify': RateLimiter.generalLimit,         // 300/min
    'api/phone-home': RateLimiter.generalLimit,              // 300/min
  };

  // Build pipeline
  Handler apiHandler;
  if (isDev) {
    apiHandler = const Pipeline()
        .addMiddleware(rateLimitMiddleware(pathTiers: rateLimitTiers))
        .addMiddleware(corsMiddleware())
        .addMiddleware(authMiddleware(jwtSecret))
        .addMiddleware(logRequests())
        .addHandler(router.call);
  } else if (db != null) {
    // Add auth middleware in production with database
    apiHandler = const Pipeline()
        .addMiddleware(rateLimitMiddleware(pathTiers: rateLimitTiers))
        .addMiddleware(authMiddleware(jwtSecret))
        .addMiddleware(logRequests())
        .addHandler(router.call);
  } else {
    apiHandler = const Pipeline()
        .addMiddleware(rateLimitMiddleware(pathTiers: rateLimitTiers))
        .addMiddleware(logRequests())
        .addHandler(router.call);
  }

  // Setup static file handler for Flutter web build
  // Priority: WEB_ROOT env var > build/web > ../build/web > /app/web (Docker)
  String webRoot = Platform.environment['WEB_ROOT'] ?? '';
  if (webRoot.isEmpty || !Directory(webRoot).existsSync()) {
    // Try local build directories (for dev/E2E testing)
    // Check both paths: running from yaimbo-web/ or from yaimbo-web/server/
    const localPaths = ['build/web', '../build/web'];
    webRoot = '/app/web'; // Default to Docker path
    for (final path in localPaths) {
      if (Directory(path).existsSync()) {
        webRoot = path;
        break;
      }
    }
  }
  Handler handler;

  if (Directory(webRoot).existsSync()) {
    // Serve API first, then fall back to static files
    final staticHandler = createStaticHandler(
      webRoot,
      defaultDocument: 'index.html',
    );

    // Read index.html for SPA routing fallback
    final indexFile = File('$webRoot/index.html');
    final indexHtml = indexFile.existsSync() ? indexFile.readAsStringSync() : null;

    // Custom handler that serves index.html for non-API routes (SPA routing)
    FutureOr<Response> spaHandler(Request request) async {
      // If it's an API request, don't serve static
      if (request.url.path.startsWith('api/') ||
          request.url.path == 'health') {
        return Response.notFound('Not found');
      }

      // Try static file first
      final staticResponse = await staticHandler(request);
      if (staticResponse.statusCode != 404) {
        return staticResponse;
      }

      // If static file not found and we have index.html, serve it for SPA routing
      if (indexHtml != null) {
        return Response.ok(
          indexHtml,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }

      return staticResponse;
    }

    handler = Cascade()
        .add(apiHandler)
        .add(spaHandler)
        .handler;

    print('Serving Flutter web from $webRoot');
  } else {
    // No web assets - API only mode
    handler = apiHandler;
    print('No web assets found at $webRoot - API only mode');
  }

  // Start server
  final server = await shelf_io.serve(handler, host, port);
  print('Yaimbo License Portal Server running on http://${server.address.host}:${server.port}');

  if (isDev) {
    print('Development mode enabled (CORS allowed)');
  }

  // Handle shutdown
  ProcessSignal.sigint.watch().listen((_) async {
    print('\nShutting down...');
    await server.close();
    await db?.close();
    exit(0);
  });
}
