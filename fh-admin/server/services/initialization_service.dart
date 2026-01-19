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

  /// Check if a yaimbo account is linked
  Future<bool> hasLinkedAccount() async {
    final email = await redisService.get('fh:account:email');
    final token = await redisService.get('fh:account:token');
    return email != null && email.isNotEmpty && token != null && token.isNotEmpty;
  }

  /// Get initialization status for the setup API
  Future<Map<String, dynamic>> getStatus() async {
    final initialized = await isInitialized();
    final hasAccount = await hasLinkedAccount();

    return {
      'initialized': initialized,
      'has_account': hasAccount,
      'needs_setup': !initialized || !hasAccount,
    };
  }

  // ============================================
  // Account Email (from linked yaimbo account)
  // ============================================

  /// Get super admin email (from linked yaimbo account)
  Future<String?> getSuperAdminEmail() async {
    return await redisService.get('fh:account:email');
  }

  /// Set super admin email (from linked yaimbo account)
  Future<void> setSuperAdminEmail(String email) async {
    await redisService.set('fh:account:email', email);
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

  /// Seed all default data (config, DoS, bot signatures, license, quota presets, custom WAF rules)
  /// Also runs migration to convert old plans to quota presets
  Future<void> seedAllDefaults() async {
    await seedConfigDefaults();
    await seedDosDefaults();
    await seedBotSignatures();
    await seedInstanceId();
    await seedDefaultPublicKey();
    await seedQuotaPresets();
    await seedCustomWafRules();
    await migratePlansToPresets(); // Migrate any existing plans to presets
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

    // Default production public key for license validation
    // This is the Ed25519 public key corresponding to the private key
    // used by the yaimbo-web license portal to sign licenses.
    const publicKeyBase64 = '6mhjG2uao9KFPBeuxYfa0rrtOWmRK3zI+wu3tKhm9dk=';
    await redisService.set('fh:license:public_key', publicKeyBase64);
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

  /// Migrate tenants from old plan system to quota presets
  /// Maps plan names to preset levels and cleans up old plan keys
  Future<void> migratePlansToPresets() async {
    // Plan to preset mapping
    const planToPreset = {
      'free': '1',
      'starter': '1',
      'personal': '1',
      'standard': '2',
      'growth': '2',
      'professional': '2',
      'business': '3',
      'unlimited': '4',
      'agency': '4',
      'system': '4', // Default tenant gets unlimited
    };

    // Get all tenants
    final tenants = await redisService.smembers('fh:tenants');

    for (final tenantId in tenants) {
      final metadata = await redisService.hgetall('fh:tenant:$tenantId:metadata');
      final currentPlan = metadata['plan'];
      final hasPreset = metadata['quota_preset'] != null;

      // Skip if already has quota_preset or no plan set
      if (hasPreset || currentPlan == null) continue;

      // Map plan to preset level
      final presetLevel = planToPreset[currentPlan.toLowerCase()] ?? '1';

      // Set the quota_preset
      await redisService.hset('fh:tenant:$tenantId:metadata', 'quota_preset', presetLevel);

      // Remove old plan fields
      await redisService.hdel('fh:tenant:$tenantId:metadata', 'plan');
      await redisService.hdel('fh:tenant:$tenantId:metadata', 'plan_changed_at');

      print('[Migration] Tenant $tenantId: plan "$currentPlan" -> preset level $presetLevel');
    }

    // Clean up old plan keys (optional - keeps database clean)
    final oldPlanIds = await redisService.smembers('fh:plans');
    for (final planId in oldPlanIds) {
      await redisService.del('fh:plan:$planId');
    }
    if (oldPlanIds.isNotEmpty) {
      await redisService.del('fh:plans');
      print('[Migration] Cleaned up ${oldPlanIds.length} old plan definitions');
    }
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

  /// Seed quota presets for tenant licensing (Professional+ tiers only)
  /// Levels 1-4 are hardcoded; names and values are editable by super-admin
  Future<void> seedQuotaPresets() async {
    final existing = await redisService.hlen('fh:quota:presets');
    if (existing > 0) return;

    // Level 1: Starter - entry level (free tier)
    await redisService.hset(
      'fh:quota:presets',
      '1',
      jsonEncode({
        'name': 'Starter',
        'max_domains': 1,
        'max_rps': 100,
        'max_bandwidth': 10737418240, // 10 GB in bytes
        'price_monthly': 0, // cents ($0)
        'price_yearly': 0, // cents ($0)
      }),
    );

    // Level 2: Growth - moderate usage
    await redisService.hset(
      'fh:quota:presets',
      '2',
      jsonEncode({
        'name': 'Growth',
        'max_domains': 5,
        'max_rps': 500,
        'max_bandwidth': 107374182400, // 100 GB in bytes
        'price_monthly': 2500, // cents ($25)
        'price_yearly': 25000, // cents ($250)
      }),
    );

    // Level 3: Business - high usage
    await redisService.hset(
      'fh:quota:presets',
      '3',
      jsonEncode({
        'name': 'Business',
        'max_domains': 25,
        'max_rps': 2000,
        'max_bandwidth': 536870912000, // 500 GB in bytes
        'price_monthly': 7500, // cents ($75)
        'price_yearly': 75000, // cents ($750)
      }),
    );

    // Level 4: Unlimited - no restrictions (0 = unlimited)
    await redisService.hset(
      'fh:quota:presets',
      '4',
      jsonEncode({
        'name': 'Unlimited',
        'max_domains': 0,
        'max_rps': 0,
        'max_bandwidth': 0,
        'price_monthly': 15000, // cents ($150)
        'price_yearly': 150000, // cents ($1500)
      }),
    );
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
        '/backup.sql',
        '/database.sql',
        '/dump.sql',
        '/db.sql',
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
        'PostmanRuntime/*',
        'PHP/*',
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

    // header_anomalies
    await redisService.hmset('fh:bot_signatures:header_anomalies', {
      'name': 'Header Anomalies',
      'description':
          'Detects suspicious header patterns: proxy indicators (Via header), spoofed X-Forwarded-For chains with private/localhost IPs, and fake browser fingerprints (browser UA without Accept-Language)',
      'performance': 'low',
      'header_rules': jsonEncode([
        'Via', // Via header present = proxy indicator
        '@browser-missing-accept-language', // Browser UA without Accept-Language
        '@xff-spoofed', // XFF contains localhost/private IPs
      ]),
    });
  }

  // ============================================
  // Custom WAF Rules Seeding
  // ============================================

  /// Seed custom WAF rules that fill detection gaps in standard OWASP CRS.
  ///
  /// These rules provide targeted detection for common attack patterns that
  /// are either missed by CRS balanced tier or only caught by libinjection
  /// (which has high false positive rates).
  ///
  /// Custom rules are stored alongside CRS rules but are prefixed with
  /// "CUSTOM-" to distinguish them.
  Future<void> seedCustomWafRules() async {
    // Check if custom rules already exist
    final existingSqli =
        await redisService.hget('fh:crs:rules:sqli', 'CUSTOM-001');
    if (existingSqli != null) return;

    // CUSTOM-001: Simple SQL Injection boolean patterns
    // Detects: ' OR 1=1--, ' AND 1=1#, ' WHERE 1=1
    // These patterns are normally only caught by libinjection (rule 942100)
    // which has high false positive rates on benign text.
    await redisService.hset(
      'fh:crs:rules:sqli',
      'CUSTOM-001',
      jsonEncode({
        'id': 'CUSTOM-001',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'ARGS_NAMES'},
          {'name': 'REQUEST_COOKIES'},
          {'name': 'REQUEST_COOKIES_NAMES'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        'operator_value':
            r"(?i)'\s*(or|and|where)\s+[0-9]+\s*[=<>]\s*[0-9]+",
        'operator_negated': false,
        'transformations': ['urlDecode', 'htmlEntityDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'sqli',
        'paranoia_level': 1,
        'msg': 'SQL Injection: Boolean injection pattern detected',
        'tags': ['custom-rule', 'sqli', 'boolean-injection'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-002: Shell command injection after metacharacters
    // Detects: ;netstat -a, & ping -i, |id -a, etc.
    // CRS balanced tier expects full paths (bin/netstat) rather than bare commands.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-002',
      jsonEncode({
        'id': 'CUSTOM-002',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        'operator_value':
            r'(?i)[;&|]\s*(netstat|ping|ls|id|whoami|bash|sh|curl|wget)\s+(-|/|[0-9])',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: Command after shell metacharacter',
        'tags': ['custom-rule', 'rce', 'command-injection'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-003: cat command with system paths
    // Detects: cat /etc/passwd, cat /var/log, etc.
    // Standalone detection for path-based file reading attacks.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-003',
      jsonEncode({
        'id': 'CUSTOM-003',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        'operator_value': r'(?i)cat\s+/(etc|var|tmp|home|bin|usr|root)',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: cat with system path',
        'tags': ['custom-rule', 'rce', 'file-read'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-004: Overlong UTF-8 encoded path traversal
    // Detects: %c0%af, %e0%80%af, %f0%80%80%af, %f8%80%80%80%af, etc.
    // These are invalid overlong UTF-8 encodings of / and \ used to bypass filters.
    // Overlong UTF-8 encodings have NO legitimate use - they are always attack attempts.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-004',
      jsonEncode({
        'id': 'CUSTOM-004',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches URL-encoded overlong UTF-8 patterns for / (0x2F) and \ (0x5C)
        // 2-byte overlong: %c0%af (/) or %c0%9c or %c1%9c (\)
        // 3-byte overlong: %e0%80%af (/)
        // 4-byte overlong: %f0%80%80%af (/)
        // 5-byte overlong: %f8%80%80%80%af (/)
        'operator_value':
            r'(?i)%([cC][01]%[89aAbB][cCfF]|[eE]0%80%[aAbB][fF]|[fF]0%80%80%[aAbB][fF]|[fF]8%80%80%80%[aAbB][fF])',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Overlong UTF-8 encoded slash/backslash',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'utf8-overlong'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-005: Null byte path traversal
    // Detects: ..%00/, ..%01/, ..%01\, etc.
    // These use control characters after ".." to evade basic traversal detection.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-005',
      jsonEncode({
        'id': 'CUSTOM-005',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches ..%XX where XX is 00-1f (control characters) followed by / or \
        // Also matches the URL-encoded backslash %5c
        'operator_value': r'(?i)\.\.(%0[0-9a-f]|%1[0-9a-f])[/\\%]',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Null byte/control character injection',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'null-byte'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-006: Windows UNC path injection
    // Detects: \\server\share, \\0::001\c$\windows, etc.
    // UNC paths can be used to access remote or local Windows shares.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-006',
      jsonEncode({
        'id': 'CUSTOM-006',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches \\ followed by server name (alphanumeric, dots, colons) then another \
        // Also matches URL-encoded version %5c%5c
        'operator_value': r'(?i)(\\\\|%5[cC]%5[cC])[a-zA-Z0-9._:\-]+[\\%]',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Windows UNC path injection',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'unc-path', 'windows'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-007: PHP variable interpolation RCE
    // Detects: ${exec(...)}, ${passthru(...)}, ${system(...)}, etc.
    // PHP can execute code via complex variable interpolation in double-quoted strings.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-007',
      jsonEncode({
        'id': 'CUSTOM-007',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches ${func( where func is a dangerous PHP function
        'operator_value':
            r'(?i)\$\{(exec|passthru|system|shell_exec|popen|proc_open|pcntl_exec|eval|assert|preg_replace)\s*\(',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: PHP variable interpolation',
        'tags': ['custom-rule', 'rce', 'php', 'variable-interpolation'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-008: Obfuscated Log4Shell (nested lookups)
    // Detects: ${${...}...}, nested Log4j lookup patterns used to evade detection.
    // Standard Log4Shell detection looks for ${jndi: but attackers use nesting.
    await redisService.hset(
      'fh:crs:rules:java',
      'CUSTOM-008',
      jsonEncode({
        'id': 'CUSTOM-008',
        'phase': 2,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_HEADERS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches nested ${ patterns: ${${ or ${{
        'operator_value': r'(?i)\$\{\s*\$\{',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'java',
        'paranoia_level': 1,
        'msg': 'Log4Shell: Obfuscated nested lookup pattern',
        'tags': ['custom-rule', 'java', 'log4j', 'jndi', 'cve-2021-44228'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-009: Shell variable obfuscation
    // Detects: $var/bin$var, $x/etc$y/passwd, etc.
    // Attackers use empty shell variables to obfuscate paths.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-009',
      jsonEncode({
        'id': 'CUSTOM-009',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches $variable/(bin|etc|usr|var|tmp|home)$variable
        'operator_value':
            r'(?i)\$[a-zA-Z_][a-zA-Z0-9_]*/(bin|etc|usr|var|tmp|home|root|windows|system32)\$[a-zA-Z_]',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: Shell variable path obfuscation',
        'tags': ['custom-rule', 'rce', 'shell', 'obfuscation'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-010: Base64 encoded payload in path parameters
    // Detects: file=L2V0Yy9wYXNzd2Q= (base64 of /etc/passwd)
    // Attackers encode payloads in base64 to bypass pattern detection.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-010',
      jsonEncode({
        'id': 'CUSTOM-010',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches common file-related param names with base64 content (20+ chars ending in = or ==)
        'operator_value':
            r'(?i)(file|path|dir|read|include|require|load|template|page|doc|src)=[^&]*[a-zA-Z0-9+/]{20,}={0,2}',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'WARNING',
        'score_delta': 3,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Possible base64-encoded payload in path parameter',
        'tags': ['custom-rule', 'lfi', 'base64', 'encoding'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-011: C-style hex encoding path traversal (0x2f = /)
    // Detects: ..0x2f..0x2f, ..0x5c..0x5c, etc.
    // Attackers use C-style hex notation to bypass URL-decoding-based detection.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-011',
      jsonEncode({
        'id': 'CUSTOM-011',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches ..0x2f or ..0x5c (C-style hex for / and \)
        'operator_value': r'(?i)\.\.0x(2[fF]|5[cC])',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: C-style hex encoding (0x2f/0x5c)',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'hex-encoding'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-012: Double URL encoding path traversal
    // Detects: ..%252f (double encoded /), ..%255c (double encoded \)
    // When servers decode twice, %25 becomes % then %2f becomes /
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-012',
      jsonEncode({
        'id': 'CUSTOM-012',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches ..%25XX (double encoded) where XX could become / or \
        'operator_value': r'(?i)\.\.%25(2[eEfF]|5[cCeE])',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Double URL encoding detected',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'double-encoding'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-013: Encoded dot sequences
    // Detects: %2e%2e/ (encoded ..), %2e./, .%2e/
    // Mixed encoding of dots with slashes for traversal.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-013',
      jsonEncode({
        'id': 'CUSTOM-013',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches various encoded dot combinations before /
        'operator_value': r'(?i)(%2[eE]\.|\\.%2[eE]|%2[eE]%2[eE])[/\\%]',
        'operator_negated': false,
        'transformations': [],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Encoded dot sequence detected',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'encoded-dots'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-014: Command substitution with backticks
    // Detects: $(`cmd`), `cmd`, etc.
    // Backtick command substitution for RCE.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-014',
      jsonEncode({
        'id': 'CUSTOM-014',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches backtick command execution patterns
        'operator_value': r'`[^`]*\b(cat|ls|id|whoami|pwd|wget|curl|nc|bash|sh|python|perl|ruby|php)\b',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: Backtick command substitution',
        'tags': ['custom-rule', 'rce', 'command-substitution', 'backtick'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-015: Dollar-paren command substitution
    // Detects: $(cmd), $( cmd ), etc.
    // Modern shell command substitution syntax.
    await redisService.hset(
      'fh:crs:rules:rce',
      'CUSTOM-015',
      jsonEncode({
        'id': 'CUSTOM-015',
        'phase': 2,
        'variables': [
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches $(cmd) patterns with common commands
        'operator_value':
            r'(?i)\$\(\s*`?[^)]*\b(cat|ls|id|whoami|pwd|wget|curl|nc|bash|sh|python|perl|ruby|php|echo|printf|dir|uname)\b',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'rce',
        'paranoia_level': 1,
        'msg': 'Remote Command Execution: Dollar-paren command substitution',
        'tags': ['custom-rule', 'rce', 'command-substitution'],
        'performance_tier': 'balanced',
      }),
    );

    // CUSTOM-016: Quadruple dot traversal
    // Detects: ..../, ....\\, etc.
    // Some parsers normalize .... to .. enabling traversal.
    await redisService.hset(
      'fh:crs:rules:lfi',
      'CUSTOM-016',
      jsonEncode({
        'id': 'CUSTOM-016',
        'phase': 1,
        'variables': [
          {'name': 'REQUEST_URI'},
          {'name': 'REQUEST_URI_RAW'},
          {'name': 'ARGS'},
          {'name': 'REQUEST_BODY'},
        ],
        'operator_type': 'rx',
        // Matches 4+ dots followed by path separator
        'operator_value': r'\.{4,}[/\\]',
        'operator_negated': false,
        'transformations': ['urlDecode'],
        'action': 'block',
        'severity': 'CRITICAL',
        'score_delta': 5,
        'category': 'lfi',
        'paranoia_level': 1,
        'msg': 'Path Traversal: Quadruple dot sequence detected',
        'tags': ['custom-rule', 'lfi', 'path-traversal', 'multi-dot'],
        'performance_tier': 'balanced',
      }),
    );

    print('[Init] Seeded 16 custom WAF rules (CUSTOM-001 to CUSTOM-016)');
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

    // Set metadata (quota_preset '4' = Unlimited for default tenant)
    await redisService.hmset('fh:tenant:$tenantId:metadata', {
      'description': 'Default system tenant from fh-client.config',
      'created_by': 'system',
      'quota_preset': '4',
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
