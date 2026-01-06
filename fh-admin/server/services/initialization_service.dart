import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dbcrypt/dbcrypt.dart';

import '../redis_service.dart';

/// Service for handling first-run initialization and setup
class InitializationService {
  final RedisService redisService;

  InitializationService({required this.redisService});

  // ============================================
  // Password Validation
  // ============================================

  /// Validate password meets requirements (min 12 chars)
  static String? validatePassword(String password) {
    if (password.length < 12) {
      return 'Password must be at least 12 characters';
    }
    return null; // Valid
  }

  // ============================================
  // Initialization Detection
  // ============================================

  /// Check if the system has been initialized
  Future<bool> isInitialized() async {
    final initialized = await redisService.get('fh:initialized');
    return initialized == 'true';
  }

  /// Check if super admin password has been set
  Future<bool> hasSuperAdminPassword() async {
    final password = await redisService.get('fh:admin:password');
    return password != null && password.isNotEmpty;
  }

  /// Get initialization status for the setup API
  Future<Map<String, dynamic>> getStatus() async {
    final initialized = await isInitialized();
    final hasPassword = await hasSuperAdminPassword();

    return {
      'initialized': initialized,
      'has_password': hasPassword,
      'needs_setup': !initialized || !hasPassword,
    };
  }

  // ============================================
  // Super Admin Password Management
  // ============================================

  /// Set the super admin password (stores bcrypt hash) and optional email
  Future<void> setSuperAdminPassword(String password, {String? email}) async {
    final hash = DBCrypt().hashpw(password, DBCrypt().gensalt());
    await redisService.set('fh:admin:password', hash);
    if (email != null && email.isNotEmpty) {
      await redisService.set('fh:admin:email', email);
    }
  }

  /// Get super admin email
  Future<String?> getSuperAdminEmail() async {
    return await redisService.get('fh:admin:email');
  }

  /// Set super admin email
  Future<void> setSuperAdminEmail(String email) async {
    await redisService.set('fh:admin:email', email);
  }

  /// Verify super admin password against stored hash
  Future<bool> verifySuperAdminPassword(String password) async {
    final hash = await redisService.get('fh:admin:password');
    if (hash == null || hash.isEmpty) {
      return false;
    }

    try {
      return DBCrypt().checkpw(password, hash);
    } catch (e) {
      return false;
    }
  }

  // ============================================
  // Mark Initialization Complete
  // ============================================

  /// Mark the system as fully initialized
  Future<void> markInitialized() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.set('fh:initialized', 'true');
    await redisService.set('fh:initialized:timestamp', now.toString());
  }

  // ============================================
  // Seed All Default Data
  // ============================================

  /// Seed all default data (plans, config, DoS, bot signatures, license)
  Future<void> seedAllDefaults() async {
    await seedPlans();
    await seedConfigDefaults();
    await seedDosDefaults();
    await seedBotSignatures();
    await seedInstanceId();
    await seedDefaultPublicKey();
  }

  // ============================================
  // License System Seeding
  // ============================================

  /// Generate and store a unique instance ID during first-run setup.
  /// This ID is immutable once created and used for license binding.
  Future<String> seedInstanceId() async {
    // Check if already exists (should not be regenerated)
    final existingId = await redisService.get('fh:instance:id');
    if (existingId != null && existingId.isNotEmpty) {
      return existingId;
    }

    // Generate UUID v4
    final instanceId = _generateUuid();
    await redisService.set('fh:instance:id', instanceId);
    return instanceId;
  }

  /// Get the instance ID (returns existing or generates new if not exists)
  Future<String> getInstanceId() async {
    return await seedInstanceId();
  }

  /// Seed the default Ed25519 public key for license validation.
  /// The public key can be overridden via YAIMBO_LICENSE_PUBLIC_KEY env var.
  Future<void> seedDefaultPublicKey() async {
    // Check if already set (don't overwrite user-configured key)
    final existing = await redisService.get('fh:license:public_key');
    if (existing != null && existing.isNotEmpty) return;

    // Allow env var override for testing/custom deployments
    final envKey = Platform.environment['YAIMBO_LICENSE_PUBLIC_KEY'];
    if (envKey != null && envKey.isNotEmpty) {
      await redisService.set('fh:license:public_key', envKey);
      return;
    }

    // Default public key - this should be replaced with the actual production key
    // generated by the license portal. For now, we leave it empty to indicate
    // that no public key has been configured yet.
    // In production, this would be a hardcoded base64-encoded Ed25519 public key.
    //
    // NOTE: Without a valid public key, license validation will fail and the
    // system will operate in trial mode.
  }

  /// Set a custom public key for license validation
  Future<void> setPublicKey(String publicKeyBase64) async {
    await redisService.set('fh:license:public_key', publicKeyBase64);
  }

  /// Get the configured public key
  Future<String?> getPublicKey() async {
    return await redisService.get('fh:license:public_key');
  }

  /// Generate a UUID v4
  String _generateUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));

    // Set version (4) and variant bits
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 1

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// Seed default subscription plans if not exist
  Future<void> seedPlans() async {
    final existingPlans = await redisService.smembers('fh:plans');
    if (existingPlans.isNotEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // Free Plan
    await redisService.sadd('fh:plans', 'free');
    await redisService.hmset('fh:plan:free', {
      'name': 'Free',
      'description': 'Perfect for getting started and small projects',
      'quotas': jsonEncode({
        'max_routes': 3,
        'max_domains': 1,
        'max_rps': 100,
        'max_apikeys': 2,
        'max_bandwidth': 10,
      }),
      'price_monthly': '0',
      'features': jsonEncode([
        'Basic routing',
        'SSL/TLS termination',
        'Community support',
      ]),
      'selectable': 'true',
      'display_order': '1',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });

    // Starter Plan
    await redisService.sadd('fh:plans', 'starter');
    await redisService.hmset('fh:plan:starter', {
      'name': 'Starter',
      'description': 'For small teams getting started with production workloads',
      'quotas': jsonEncode({
        'max_routes': 10,
        'max_domains': 3,
        'max_rps': 500,
        'max_apikeys': 5,
        'max_bandwidth': 100,
      }),
      'price_monthly': '2900',
      'price_yearly': '29000',
      'features': jsonEncode([
        'Everything in Free',
        'Priority routing',
        'Email support',
        'Basic analytics',
      ]),
      'selectable': 'true',
      'display_order': '2',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });

    // Pro Plan
    await redisService.sadd('fh:plans', 'pro');
    await redisService.hmset('fh:plan:pro', {
      'name': 'Pro',
      'description': 'For growing teams and production workloads',
      'quotas': jsonEncode({
        'max_routes': 50,
        'max_domains': 15,
        'max_rps': 2000,
        'max_apikeys': 20,
        'max_bandwidth': 500,
      }),
      'price_monthly': '9900',
      'price_yearly': '99000',
      'features': jsonEncode([
        'Everything in Starter',
        'Advanced load balancing',
        'Real-time metrics',
        'Webhook notifications',
        'Priority support',
      ]),
      'selectable': 'true',
      'display_order': '3',
      'badge': 'Popular',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });

    // Business Plan
    await redisService.sadd('fh:plans', 'business');
    await redisService.hmset('fh:plan:business', {
      'name': 'Business',
      'description': 'For larger teams with advanced requirements',
      'quotas': jsonEncode({
        'max_routes': 200,
        'max_domains': 50,
        'max_rps': 10000,
        'max_apikeys': 100,
        'max_bandwidth': 2000,
      }),
      'price_monthly': '29900',
      'price_yearly': '299000',
      'features': jsonEncode([
        'Everything in Pro',
        'Custom health checks',
        'Advanced analytics',
        'Dedicated support',
        'SLA guarantee',
      ]),
      'selectable': 'true',
      'display_order': '4',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });

    // Enterprise Plan
    await redisService.sadd('fh:plans', 'enterprise');
    await redisService.hmset('fh:plan:enterprise', {
      'name': 'Enterprise',
      'description': 'For large organizations with custom requirements',
      'quotas': jsonEncode({
        'max_routes': 1000,
        'max_domains': 200,
        'max_rps': 100000,
        'max_apikeys': 500,
        'max_bandwidth': 0,
      }),
      'price_monthly': '-1',
      'features': jsonEncode([
        'Everything in Business',
        'Unlimited bandwidth',
        'Custom integrations',
        'Dedicated account manager',
        'On-premise deployment option',
        'Custom SLA',
      ]),
      'selectable': 'true',
      'display_order': '5',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });

    // Custom Plan (internal use)
    await redisService.sadd('fh:plans', 'custom');
    await redisService.hmset('fh:plan:custom', {
      'name': 'Custom',
      'description': 'Custom quota configuration set by administrator',
      'quotas': jsonEncode({}),
      'price_monthly': '-1',
      'features': jsonEncode([]),
      'selectable': 'false',
      'display_order': '99',
      'created_at': now.toString(),
      'updated_at': now.toString(),
    });
  }

  /// Seed global config defaults if not exist
  Future<void> seedConfigDefaults() async {
    final existing = await redisService.hlen('fh:config:defaults');
    if (existing > 0) return;

    await redisService.hmset('fh:config:defaults', {
      'dead_upstream_cooldown': '30',
      'failures_until_dead': '3',
      'health_check_timeout': '5',
      'default_health_check_interval': '10',
      'max_retries': '1',
      'max_body_size': '10485760',
    });
  }

  /// Seed DoS protection defaults if not exist
  Future<void> seedDosDefaults() async {
    final existing = await redisService.hlen('fh:config:dos:defaults');
    if (existing > 0) return;

    await redisService.hmset('fh:config:dos:defaults', {
      'enabled': 'true',
      'mode': 'block',
      'ip_burst_limit': '100',
      'ip_sustained_limit': '1000',
      'tenant_limit': '10000',
      'adaptive_enabled': 'true',
      'slowloris_enabled': 'true',
      'slowloris_threshold': '5',
      'ddos_detection_enabled': 'true',
      'auto_block_threshold': '5',
      'auto_block_duration_secs': '3600',
    });
  }

  /// Seed bot protection signatures if not exist
  Future<void> seedBotSignatures() async {
    // Check if any signatures exist
    final keys = await redisService.scan('fh:bot_signatures:*');
    if (keys.isNotEmpty) return;

    // credential_probing
    await redisService.hmset('fh:bot_signatures:credential_probing', {
      'name': 'Credential/Secret Probing',
      'description':
          'Blocks requests for sensitive config files like .env, .git/config, wp-config.php',
      'performance': 'low',
      'path_patterns': jsonEncode([
        '/.env',
        '/.env.local',
        '/.env.production',
        '/.env.backup',
        '/.git/config',
        '/.git/HEAD',
        '/.git/objects/*',
        '/wp-config.php',
        '/wp-config.php.bak',
        '/wp-config.php.old',
        '/config.json',
        '/config.php',
        '/config.yaml',
        '/config.yml',
        '/.aws/credentials',
        '/.ssh/id_rsa',
        '/.ssh/authorized_keys',
        '/.npmrc',
        '/.docker/config.json',
        '/sftp-config.json',
        '/.vscode/sftp.json',
        '/application.properties',
        '/application.yml',
        '/database.yml',
        '/secrets.json',
        '/credentials.json',
        '/.htpasswd',
        '/.htaccess',
      ]),
    });

    // security_scanners
    await redisService.hmset('fh:bot_signatures:security_scanners', {
      'name': 'Security Scanners',
      'description': 'Blocks known vulnerability scanners like Nmap, zgrab, Censys',
      'performance': 'low',
      'ua_patterns': jsonEncode([
        '*Nmap*',
        '*nmap*',
        '*zgrab*',
        '*masscan*',
        '*Censys*',
        '*censys*',
        '*Expanse*',
        '*expanse*',
        '*l9explore*',
        '*l9tcpid*',
        '*InternetMeasurement*',
        '*Nuclei*',
        '*nuclei*',
        '*scaninfo*',
        '*netcraft*',
        '*qualys*',
        '*Acunetix*',
      ]),
    });

    // headless_browsers
    await redisService.hmset('fh:bot_signatures:headless_browsers', {
      'name': 'Headless Browsers',
      'description':
          'Blocks HeadlessChrome, PhantomJS, and requests with empty User-Agent',
      'performance': 'low',
      'ua_patterns': jsonEncode([
        '*HeadlessChrome*',
        '*PhantomJS*',
        '*Selenium*',
        '*WebDriver*',
        '*puppeteer*',
        '*playwright*',
      ]),
      'header_rules': jsonEncode(['!User-Agent']),
    });

    // bot_frameworks
    await redisService.hmset('fh:bot_signatures:bot_frameworks', {
      'name': 'Bot Frameworks',
      'description':
          'Blocks common HTTP libraries used for scraping. May block legitimate API clients.',
      'performance': 'medium',
      'ua_patterns': jsonEncode([
        'python-requests/*',
        'python-urllib/*',
        'aiohttp/*',
        'Go-http-client/*',
        'curl/*',
        'wget/*',
        'libwww-perl/*',
        'Ruby',
        'Java/*',
        'Apache-HttpClient/*',
        'okhttp/*',
        'axios/*',
        'node-fetch/*',
        'got/*',
        '*scrapy*',
        '*Scrapy*',
      ]),
    });

    // phpunit_rce
    await redisService.hmset('fh:bot_signatures:phpunit_rce', {
      'name': 'PHPUnit RCE (CVE-2017-9841)',
      'description':
          'Blocks eval-stdin.php exploit path used in PHPUnit RCE attacks',
      'performance': 'low',
      'path_patterns': jsonEncode([
        '*eval-stdin.php*',
        '*phpunit*',
        '/vendor/phpunit/*',
      ]),
    });

    // wordpress_attacks
    await redisService.hmset('fh:bot_signatures:wordpress_attacks', {
      'name': 'WordPress Attacks',
      'description':
          'Blocks WordPress login brute force, admin probing, and plugin exploits',
      'performance': 'medium',
      'path_patterns': jsonEncode([
        '/wp-login.php',
        '/wp-admin/*',
        '/xmlrpc.php',
        '/wp-includes/wlwmanifest.xml',
        '/wp-json/*',
        '/wp-content/plugins/*',
        '/wp-content/uploads/*',
        '/wp-config.php*',
        '/wordpress/*',
        '/.well-known/acme-challenge/../../../wp-config.php',
      ]),
    });

    // path_traversal
    await redisService.hmset('fh:bot_signatures:path_traversal', {
      'name': 'Path Traversal',
      'description': 'Blocks directory traversal attempts like ../, /etc/passwd',
      'performance': 'high',
      'path_patterns': jsonEncode([
        '*../*',
        '*..;/*',
        '*/etc/passwd*',
        '*/etc/shadow*',
        '*/proc/self/*',
        '*%2e%2e%2f*',
        '*%2e%2e/*',
        '*..%2f*',
        '*%252e%252e%252f*',
        '*/windows/system32/*',
        r'*\..\*',
      ]),
    });

    // api_discovery
    await redisService.hmset('fh:bot_signatures:api_discovery', {
      'name': 'API/Endpoint Discovery',
      'description':
          'Blocks probing for common API endpoints like actuator, swagger, metrics',
      'performance': 'low',
      'path_patterns': jsonEncode([
        '/actuator',
        '/actuator/*',
        '/swagger',
        '/swagger-ui/*',
        '/swagger.json',
        '/api-docs',
        '/api-docs/*',
        '/prometheus',
        '/prometheus/*',
        '/metrics',
        '/graphql',
        '/graphiql',
        '/.well-known/*',
        '/server-status',
        '/server-info',
        '/info',
        '/health',
        '/debug/*',
        '/trace',
        '/heapdump',
        '/threaddump',
        '/mappings',
        '/configprops',
        '/beans',
        '/auditevents',
      ]),
    });

    // admin_probing
    await redisService.hmset('fh:bot_signatures:admin_probing', {
      'name': 'Admin Panel Discovery',
      'description':
          'Blocks probing for admin panels, login pages, and management interfaces',
      'performance': 'medium',
      'path_patterns': jsonEncode([
        '/admin',
        '/admin/*',
        '/administrator',
        '/administrator/*',
        '/login',
        '/login.php',
        '/signin',
        '/phpmyadmin',
        '/phpmyadmin/*',
        '/pma',
        '/myadmin',
        '/mysql',
        '/dbadmin',
        '/manager',
        '/manager/*',
        '/console',
        '/console/*',
        '/admin.php',
        '/admincp',
        '/cpanel',
        '/webadmin',
        '/siteadmin',
        '/backend',
        '/control',
        '/controlpanel',
        '/dashboard',
        '/panel',
      ]),
    });

    // iot_device_probing
    await redisService.hmset('fh:bot_signatures:iot_device_probing', {
      'name': 'Network/IoT Device Probing',
      'description':
          'Blocks probing for routers, cameras, and IoT device vulnerabilities',
      'performance': 'low',
      'path_patterns': jsonEncode([
        '/sdk',
        '/sdk/*',
        '/HNAP1',
        '/HNAP1/*',
        '/hnap1',
        '/hnap1/*',
        '/evox/*',
        '/webui',
        '/webui/*',
        '/cgi-bin/*',
        '/setup.cgi',
        '/dnscfg.cgi',
        '/debug.cgi',
        '/goform/*',
        '/rom-0',
        '/currentsetting.htm',
        '/GponForm/*',
        '/boaform/*',
        '/tmUnblock.cgi',
        '/PSIA/*',
        '/ISAPI/*',
        '/onvif/*',
      ]),
    });

    // shell_backdoor
    await redisService.hmset('fh:bot_signatures:shell_backdoor', {
      'name': 'Shell/Backdoor Detection',
      'description':
          'Blocks attempts to access shells, command execution, and known backdoors',
      'performance': 'medium',
      'path_patterns': jsonEncode([
        '/shell',
        '/shell.php',
        '/cmd',
        '/cmd.php',
        '/exec',
        '/c99.php',
        '/r57.php',
        '/webshell*',
        '/systembc',
        '/alfa*',
        '/wso*',
        '/b374k*',
        '/c100*',
        '*.php?cmd=*',
        '*.php?exec=*',
        '*.asp?cmd=*',
        '/cgi-bin/php*',
        '/cgi-bin/*.sh',
        '/cgi-bin/*.pl',
      ]),
    });

    // protocol_anomalies
    await redisService.hmset('fh:bot_signatures:protocol_anomalies', {
      'name': 'Protocol Anomalies',
      'description':
          'Blocks malformed requests and unusual HTTP methods. May affect older browsers.',
      'performance': 'high',
      'header_rules': jsonEncode(['!Host', '!Accept']),
      'methods': jsonEncode(['PROPFIND', 'OPTIONS', 'TRACE', 'CONNECT', 'DEBUG']),
    });
  }

  // ============================================
  // Default Tenant Creation
  // ============================================

  /// Create a default tenant with the given password
  Future<void> createDefaultTenant(String password) async {
    final tenantId = 'default';
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // Hash password first (needed whether tenant exists or not)
    final passwordHash = DBCrypt().hashpw(password, DBCrypt().gensalt());

    // Check if tenant already exists
    final exists = await redisService.sismember('fh:tenants', tenantId);
    if (exists) {
      // Update the password for existing tenant
      await redisService.set('fh:tenant:$tenantId:password', passwordHash);
      return;
    }

    // Create tenant
    await redisService.sadd('fh:tenants', tenantId);
    await redisService.set('fh:tenant:$tenantId:password', passwordHash);
    await redisService.set('fh:tenant:$tenantId:status', 'active');
    await redisService.set('fh:tenant:$tenantId:enabled', 'true');
    await redisService.set('fh:tenant:$tenantId:created_at', now.toString());
    await redisService.set('fh:tenant:$tenantId:updated_at', now.toString());

    // Add localhost domain
    await redisService.set('fh:domain:localhost', tenantId);
    await redisService.set('fh:domain:localhost:verified_at', now.toString());
    await redisService.sadd('fh:tenant:$tenantId:domains', 'localhost');
    await redisService.sadd('fh:tenant:$tenantId:domains', '*');
    await redisService.sadd('fh:tenant:$tenantId:domains:verified', 'localhost');

    // Set metadata
    await redisService.hmset('fh:tenant:$tenantId:metadata', {
      'description': 'Default system tenant from fh-client.config',
      'created_by': 'system',
      'plan': 'system',
    });

    // Set unlimited quotas for default tenant
    await redisService.hmset('fh:tenant:$tenantId:quota', {
      'max_routes': '0',
      'max_domains': '0',
      'max_rps': '0',
      'max_bandwidth_mb': '0',
      'max_apikeys': '0',
    });

    // Set default config
    await redisService.hmset('fh:tenant:$tenantId:config', {
      'dead_upstream_cooldown': '30',
      'failures_until_dead': '3',
      'health_check_timeout': '5',
      'default_health_check_interval': '10',
      'max_retries': '1',
      'max_body_size': '10485760',
    });

    // Create default route
    await redisService.hset(
      'fh:tenant:$tenantId:routes',
      'default',
      jsonEncode({
        'host': '*',
        'path_prefix': '/',
        'upstreams': [
          {'url': 'http://localhost:8081', 'weight': 1},
          {'url': 'http://localhost:8082', 'weight': 1},
        ],
        'health_check_path': '/ping',
        'health_check_interval': 10,
        'priority': 0,
      }),
    );

    // Audit log
    await redisService.lpush(
      'fh:tenant:$tenantId:audit',
      jsonEncode({
        'ts': now,
        'action': 'tenant_created',
        'actor': 'setup-wizard',
        'details': {'source': 'fh-client.config'},
      }),
    );
  }
}
