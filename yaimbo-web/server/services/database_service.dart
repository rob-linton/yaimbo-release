import 'package:postgres/postgres.dart';
import 'package:uuid/uuid.dart';

import '../models/customer.dart';
import '../models/license.dart';
import '../models/instance_report.dart';
import '../models/attack_report.dart';

/// Database service for PostgreSQL operations
class DatabaseService {
  final Connection _connection;
  final _uuid = const Uuid();

  DatabaseService._(this._connection);

  /// Connect to PostgreSQL database
  static Future<DatabaseService> connect({
    required String host,
    required int port,
    required String database,
    required String username,
    required String password,
  }) async {
    final connection = await Connection.open(
      Endpoint(
        host: host,
        port: port,
        database: database,
        username: username,
        password: password,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );
    return DatabaseService._(connection);
  }

  /// Connect using connection string
  static Future<DatabaseService> connectFromUrl(String url) async {
    final uri = Uri.parse(url);
    return connect(
      host: uri.host,
      port: uri.port,
      database: uri.pathSegments.first,
      username: uri.userInfo.split(':').first,
      password: uri.userInfo.split(':').last,
    );
  }

  /// Close database connection
  Future<void> close() async {
    await _connection.close();
  }

  /// Initialize database schema
  Future<void> initSchema() async {
    // Execute each statement separately (postgres package doesn't support multiple statements)
    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id UUID PRIMARY KEY,
        email VARCHAR(255) UNIQUE NOT NULL,
        password_hash VARCHAR(255),
        stripe_customer_id VARCHAR(255),
        created_at TIMESTAMP NOT NULL DEFAULT NOW(),
        is_developer BOOLEAN DEFAULT FALSE,
        email_verified BOOLEAN DEFAULT FALSE,
        verification_token VARCHAR(255),
        verification_token_expires_at TIMESTAMP,
        verification_resend_count INT DEFAULT 0,
        verification_resend_reset_at TIMESTAMP
      )
    ''');

    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS licenses (
        id UUID PRIMARY KEY,
        customer_id UUID NOT NULL REFERENCES customers(id),
        license_key TEXT NOT NULL,
        max_domains INT NOT NULL,
        issued_at TIMESTAMP NOT NULL,
        expires_at TIMESTAMP NOT NULL,
        type VARCHAR(50) NOT NULL,
        status VARCHAR(50) NOT NULL DEFAULT 'active',
        stripe_subscription_id VARCHAR(255),
        stripe_subscription_item_id VARCHAR(255),
        bound_instance_id VARCHAR(255),
        bound_at TIMESTAMP,
        tier VARCHAR(50) NOT NULL DEFAULT 'professional',
        max_tenants INT NOT NULL DEFAULT 2,
        api_access BOOLEAN NOT NULL DEFAULT TRUE
      )
    ''');

    // Migration: Add tier and metered billing columns to existing databases (idempotent)
    await _connection.execute('''
      DO \$\$ BEGIN
        ALTER TABLE licenses ADD COLUMN IF NOT EXISTS tier VARCHAR(50) NOT NULL DEFAULT 'professional';
        ALTER TABLE licenses ADD COLUMN IF NOT EXISTS max_tenants INT NOT NULL DEFAULT 2;
        ALTER TABLE licenses ADD COLUMN IF NOT EXISTS api_access BOOLEAN NOT NULL DEFAULT TRUE;
        ALTER TABLE licenses ADD COLUMN IF NOT EXISTS stripe_subscription_item_id VARCHAR(255);
      EXCEPTION WHEN others THEN NULL; END \$\$
    ''');

    // Migration: Add email verification columns to customers table (idempotent)
    await _connection.execute('''
      DO \$\$ BEGIN
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS email_verified BOOLEAN DEFAULT FALSE;
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS verification_token VARCHAR(255);
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS verification_token_expires_at TIMESTAMP;
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS verification_resend_count INT DEFAULT 0;
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS verification_resend_reset_at TIMESTAMP;
      EXCEPTION WHEN others THEN NULL; END \$\$
    ''');

    // Migration: Add instance auth columns to customers table (idempotent)
    await _connection.execute('''
      DO \$\$ BEGIN
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS pending_instance_id VARCHAR(255);
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS refresh_token VARCHAR(255);
        ALTER TABLE customers ADD COLUMN IF NOT EXISTS refresh_token_expires_at TIMESTAMP;
      EXCEPTION WHEN others THEN NULL; END \$\$
    ''');

    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS instance_reports (
        id UUID PRIMARY KEY,
        license_id UUID NOT NULL REFERENCES licenses(id),
        instance_id VARCHAR(255) NOT NULL,
        reported_at TIMESTAMP NOT NULL,
        domain_count INT NOT NULL,
        total_requests BIGINT NOT NULL,
        total_bytes_in BIGINT NOT NULL,
        total_bytes_out BIGINT NOT NULL,
        domains JSONB
      )
    ''');

    // Table for tracking sent renewal notifications (to avoid duplicates)
    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS renewal_notifications (
        notification_key VARCHAR(255) PRIMARY KEY,
        sent_at TIMESTAMP NOT NULL
      )
    ''');

    // Table for storing attack reports from phone-home (for attack dashboard)
    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS attack_reports (
        id UUID PRIMARY KEY,
        license_id UUID REFERENCES licenses(id),
        instance_id VARCHAR(255) NOT NULL,
        reported_at TIMESTAMP NOT NULL DEFAULT NOW(),
        period_hours INT DEFAULT 1,

        bot_blocked INT DEFAULT 0,
        waf_blocked INT DEFAULT 0,
        waf_warned INT DEFAULT 0,
        dos_blocked INT DEFAULT 0,
        dos_throttled INT DEFAULT 0,

        bot_by_category JSONB,
        waf_by_category JSONB,
        attack_origins JSONB
      )
    ''');

    // Table for early access signups (coming soon page)
    await _connection.execute('''
      CREATE TABLE IF NOT EXISTS early_access_signups (
        id UUID PRIMARY KEY,
        email VARCHAR(255) UNIQUE NOT NULL,
        created_at TIMESTAMP NOT NULL DEFAULT NOW()
      )
    ''');

    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_licenses_customer_id ON licenses(customer_id)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_licenses_bound_instance_id ON licenses(bound_instance_id)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_instance_reports_license_id ON instance_reports(license_id)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_instance_reports_reported_at ON instance_reports(reported_at)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_attack_reports_license_id ON attack_reports(license_id)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_attack_reports_reported_at ON attack_reports(reported_at)');
    await _connection.execute('CREATE INDEX IF NOT EXISTS idx_attack_reports_origins ON attack_reports USING GIN(attack_origins)');
  }

  // ============== Customer Operations ==============

  /// Create a new customer
  Future<Customer> createCustomer({
    required String email,
    String? passwordHash,
    String? stripeCustomerId,
    bool isDeveloper = false,
    bool emailVerified = false,
    String? verificationToken,
    DateTime? verificationTokenExpiresAt,
    String? pendingInstanceId,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();

    await _connection.execute(
      Sql.named('''
        INSERT INTO customers (id, email, password_hash, stripe_customer_id, created_at, is_developer, email_verified, verification_token, verification_token_expires_at, pending_instance_id)
        VALUES (@id, @email, @password_hash, @stripe_customer_id, @created_at, @is_developer, @email_verified, @verification_token, @verification_token_expires_at, @pending_instance_id)
      '''),
      parameters: {
        'id': id,
        'email': email,
        'password_hash': passwordHash,
        'stripe_customer_id': stripeCustomerId,
        'created_at': now,
        'is_developer': isDeveloper,
        'email_verified': emailVerified,
        'verification_token': verificationToken,
        'verification_token_expires_at': verificationTokenExpiresAt,
        'pending_instance_id': pendingInstanceId,
      },
    );

    return Customer(
      id: id,
      email: email,
      stripeCustomerId: stripeCustomerId,
      createdAt: now,
      isDeveloper: isDeveloper,
      passwordHash: passwordHash,
      emailVerified: emailVerified,
      verificationToken: verificationToken,
      verificationTokenExpiresAt: verificationTokenExpiresAt,
      pendingInstanceId: pendingInstanceId,
    );
  }

  /// Get customer by ID
  Future<Customer?> getCustomerById(String id) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM customers WHERE id = @id'),
      parameters: {'id': id},
    );

    if (result.isEmpty) return null;
    return _customerFromRow(result.first);
  }

  /// Get customer by email
  Future<Customer?> getCustomerByEmail(String email) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM customers WHERE email = @email'),
      parameters: {'email': email},
    );

    if (result.isEmpty) return null;
    return _customerFromRow(result.first);
  }

  /// Update customer Stripe ID
  Future<void> updateCustomerStripeId(String customerId, String stripeCustomerId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers SET stripe_customer_id = @stripe_id WHERE id = @id
      '''),
      parameters: {'id': customerId, 'stripe_id': stripeCustomerId},
    );
  }

  /// Delete customer and all related data (cascading delete)
  Future<void> deleteCustomer(String customerId) async {
    // Delete in order due to foreign key constraints:
    // 1. instance_reports (references licenses)
    // 2. licenses (references customers)
    // 3. customers
    await _connection.execute(
      Sql.named('''
        DELETE FROM instance_reports
        WHERE license_id IN (SELECT id FROM licenses WHERE customer_id = @id)
      '''),
      parameters: {'id': customerId},
    );
    await _connection.execute(
      Sql.named('DELETE FROM licenses WHERE customer_id = @id'),
      parameters: {'id': customerId},
    );
    await _connection.execute(
      Sql.named('DELETE FROM customers WHERE id = @id'),
      parameters: {'id': customerId},
    );
  }

  Customer _customerFromRow(ResultRow row) {
    final map = row.toColumnMap();
    return Customer(
      id: map['id'] as String,
      email: map['email'] as String,
      stripeCustomerId: map['stripe_customer_id'] as String?,
      createdAt: map['created_at'] as DateTime,
      isDeveloper: map['is_developer'] as bool? ?? false,
      passwordHash: map['password_hash'] as String?,
      emailVerified: map['email_verified'] as bool? ?? false,
      verificationToken: map['verification_token'] as String?,
      verificationTokenExpiresAt: map['verification_token_expires_at'] as DateTime?,
      pendingInstanceId: map['pending_instance_id'] as String?,
      refreshToken: map['refresh_token'] as String?,
      refreshTokenExpiresAt: map['refresh_token_expires_at'] as DateTime?,
    );
  }

  // ============== Email Verification Operations ==============

  /// Get customer by verification token
  Future<Customer?> getCustomerByVerificationToken(String token) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM customers WHERE verification_token = @token'),
      parameters: {'token': token},
    );

    if (result.isEmpty) return null;
    return _customerFromRow(result.first);
  }

  /// Mark customer email as verified and clear token
  Future<void> verifyCustomerEmail(String customerId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET email_verified = TRUE,
            verification_token = NULL,
            verification_token_expires_at = NULL,
            verification_resend_count = 0,
            verification_resend_reset_at = NULL
        WHERE id = @id
      '''),
      parameters: {'id': customerId},
    );
  }

  /// Set verification token for a customer (used for initial registration and resend)
  Future<void> setVerificationToken(String customerId, String token, DateTime expiresAt) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET verification_token = @token,
            verification_token_expires_at = @expires_at
        WHERE id = @id
      '''),
      parameters: {
        'id': customerId,
        'token': token,
        'expires_at': expiresAt,
      },
    );
  }

  /// Check if customer can resend verification (rate limiting: max 3 per hour)
  Future<bool> canResendVerification(String customerId) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT verification_resend_count, verification_resend_reset_at
        FROM customers WHERE id = @id
      '''),
      parameters: {'id': customerId},
    );

    if (result.isEmpty) return false;

    final map = result.first.toColumnMap();
    final resendCount = map['verification_resend_count'] as int? ?? 0;
    final resetAt = map['verification_resend_reset_at'] as DateTime?;

    // If reset time has passed, allow resend
    if (resetAt == null || DateTime.now().isAfter(resetAt)) {
      return true;
    }

    // Otherwise, check if under limit
    return resendCount < 3;
  }

  /// Record a verification email resend (for rate limiting)
  Future<void> recordVerificationResend(String customerId) async {
    final now = DateTime.now();
    final resetAt = now.add(const Duration(hours: 1));

    await _connection.execute(
      Sql.named('''
        UPDATE customers SET
          verification_resend_count = CASE
            WHEN verification_resend_reset_at IS NULL OR verification_resend_reset_at < @now
            THEN 1
            ELSE verification_resend_count + 1
          END,
          verification_resend_reset_at = CASE
            WHEN verification_resend_reset_at IS NULL OR verification_resend_reset_at < @now
            THEN @reset_at
            ELSE verification_resend_reset_at
          END
        WHERE id = @id
      '''),
      parameters: {
        'id': customerId,
        'now': now,
        'reset_at': resetAt,
      },
    );
  }

  // ============== Instance Auth Operations ==============

  /// Set refresh token for a customer
  Future<void> setRefreshToken(String customerId, String token, DateTime expiresAt) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET refresh_token = @token,
            refresh_token_expires_at = @expires_at
        WHERE id = @id
      '''),
      parameters: {
        'id': customerId,
        'token': token,
        'expires_at': expiresAt,
      },
    );
  }

  /// Get customer by refresh token
  Future<Customer?> getCustomerByRefreshToken(String token) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM customers WHERE refresh_token = @token'),
      parameters: {'token': token},
    );

    if (result.isEmpty) return null;
    return _customerFromRow(result.first);
  }

  /// Clear refresh token for a customer
  Future<void> clearRefreshToken(String customerId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET refresh_token = NULL,
            refresh_token_expires_at = NULL
        WHERE id = @id
      '''),
      parameters: {'id': customerId},
    );
  }

  /// Set pending instance ID for a customer (used during registration)
  Future<void> setPendingInstanceId(String customerId, String instanceId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET pending_instance_id = @instance_id
        WHERE id = @id
      '''),
      parameters: {
        'id': customerId,
        'instance_id': instanceId,
      },
    );
  }

  /// Clear pending instance ID for a customer
  Future<void> clearPendingInstanceId(String customerId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE customers
        SET pending_instance_id = NULL
        WHERE id = @id
      '''),
      parameters: {'id': customerId},
    );
  }

  /// Get first active license for a customer (for instance binding)
  Future<License?> getFirstActiveLicense(String customerId) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM licenses
        WHERE customer_id = @customer_id
          AND status = 'active'
        ORDER BY issued_at DESC
        LIMIT 1
      '''),
      parameters: {'customer_id': customerId},
    );

    if (result.isEmpty) return null;
    return _licenseFromRow(result.first);
  }

  /// Get license by bound instance ID
  Future<License?> getLicenseByBoundInstanceId(String instanceId) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM licenses
        WHERE bound_instance_id = @instance_id
        ORDER BY issued_at DESC
        LIMIT 1
      '''),
      parameters: {'instance_id': instanceId},
    );

    if (result.isEmpty) return null;
    return _licenseFromRow(result.first);
  }

  // ============== License Operations ==============

  /// Create a new license
  Future<License> createLicense({
    required String customerId,
    required String licenseKey,
    required int maxDomains,
    required DateTime expiresAt,
    required String type,
    String? stripeSubscriptionId,
    String tier = 'professional',
    int maxTenants = 2,
    bool apiAccess = true,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();

    await _connection.execute(
      Sql.named('''
        INSERT INTO licenses (id, customer_id, license_key, max_domains, max_tenants, api_access, tier, issued_at, expires_at, type, status, stripe_subscription_id)
        VALUES (@id, @customer_id, @license_key, @max_domains, @max_tenants, @api_access, @tier, @issued_at, @expires_at, @type, @status, @stripe_subscription_id)
      '''),
      parameters: {
        'id': id,
        'customer_id': customerId,
        'license_key': licenseKey,
        'max_domains': maxDomains,
        'max_tenants': maxTenants,
        'api_access': apiAccess,
        'tier': tier,
        'issued_at': now,
        'expires_at': expiresAt,
        'type': type,
        'status': LicenseStatus.active.name,
        'stripe_subscription_id': stripeSubscriptionId,
      },
    );

    return License(
      id: id,
      customerId: customerId,
      licenseKey: licenseKey,
      maxDomains: maxDomains,
      maxTenants: maxTenants,
      apiAccess: apiAccess,
      tier: tier,
      issuedAt: now,
      expiresAt: expiresAt,
      type: type,
      status: LicenseStatus.active,
      stripeSubscriptionId: stripeSubscriptionId,
    );
  }

  /// Get license by ID
  Future<License?> getLicenseById(String id) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM licenses WHERE id = @id'),
      parameters: {'id': id},
    );

    if (result.isEmpty) return null;
    return _licenseFromRow(result.first);
  }

  /// Get all licenses for a customer
  Future<List<License>> getLicensesByCustomerId(String customerId) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM licenses WHERE customer_id = @customer_id ORDER BY issued_at DESC'),
      parameters: {'customer_id': customerId},
    );

    return result.map(_licenseFromRow).toList();
  }

  /// Bind license to instance
  Future<void> bindLicenseToInstance(String licenseId, String instanceId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE licenses
        SET bound_instance_id = @instance_id, bound_at = @bound_at
        WHERE id = @id
      '''),
      parameters: {
        'id': licenseId,
        'instance_id': instanceId,
        'bound_at': DateTime.now(),
      },
    );
  }

  /// Release license from instance
  Future<void> releaseLicenseBinding(String licenseId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE licenses
        SET bound_instance_id = NULL, bound_at = NULL
        WHERE id = @id
      '''),
      parameters: {'id': licenseId},
    );
  }

  /// Update license status
  Future<void> updateLicenseStatus(String licenseId, LicenseStatus status) async {
    await _connection.execute(
      Sql.named('UPDATE licenses SET status = @status WHERE id = @id'),
      parameters: {'id': licenseId, 'status': status.name},
    );
  }

  /// Extend license expiry (for renewals)
  Future<void> extendLicenseExpiry(String licenseId, DateTime newExpiresAt) async {
    await _connection.execute(
      Sql.named('UPDATE licenses SET expires_at = @expires_at WHERE id = @id'),
      parameters: {'id': licenseId, 'expires_at': newExpiresAt},
    );
  }

  /// Update license fields (for admin editing)
  /// Supports updating: tier, max_domains, max_tenants, api_access, expires_at, status
  Future<License?> updateLicense(String licenseId, Map<String, dynamic> updates) async {
    if (updates.isEmpty) {
      return getLicenseById(licenseId);
    }

    // Build dynamic UPDATE query - only update provided fields
    final setClauses = <String>[];
    final params = <String, dynamic>{'id': licenseId};

    // Map of field names to their SQL column names and parameter handling
    final fieldMappings = {
      'tier': 'tier',
      'max_domains': 'max_domains',
      'max_tenants': 'max_tenants',
      'api_access': 'api_access',
      'expires_at': 'expires_at',
      'status': 'status',
    };

    for (final entry in updates.entries) {
      final column = fieldMappings[entry.key];
      if (column != null) {
        setClauses.add('$column = @${entry.key}');
        // Handle status enum conversion
        if (entry.key == 'status' && entry.value is LicenseStatus) {
          params[entry.key] = (entry.value as LicenseStatus).name;
        } else if (entry.key == 'status' && entry.value is String) {
          params[entry.key] = entry.value;
        } else {
          params[entry.key] = entry.value;
        }
      }
    }

    if (setClauses.isEmpty) {
      return getLicenseById(licenseId);
    }

    await _connection.execute(
      Sql.named('UPDATE licenses SET ${setClauses.join(', ')} WHERE id = @id'),
      parameters: params,
    );

    return getLicenseById(licenseId);
  }

  /// Get license by Stripe subscription ID (for webhook handlers)
  Future<License?> getLicenseBySubscriptionId(String subscriptionId) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM licenses WHERE stripe_subscription_id = @subscription_id'),
      parameters: {'subscription_id': subscriptionId},
    );

    if (result.isEmpty) return null;
    return _licenseFromRow(result.first);
  }

  /// Get customer by Stripe customer ID (for webhook handlers)
  Future<Customer?> getCustomerByStripeId(String stripeCustomerId) async {
    final result = await _connection.execute(
      Sql.named('SELECT * FROM customers WHERE stripe_customer_id = @stripe_id'),
      parameters: {'stripe_id': stripeCustomerId},
    );

    if (result.isEmpty) return null;
    return _customerFromRow(result.first);
  }

  /// Get all licenses (for developer dashboard)
  Future<List<License>> getAllLicenses({int limit = 100, int offset = 0}) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM licenses
        ORDER BY issued_at DESC
        LIMIT @limit OFFSET @offset
      '''),
      parameters: {'limit': limit, 'offset': offset},
    );

    return result.map(_licenseFromRow).toList();
  }

  License _licenseFromRow(ResultRow row) {
    final map = row.toColumnMap();
    return License(
      id: map['id'] as String,
      customerId: map['customer_id'] as String,
      licenseKey: map['license_key'] as String,
      maxDomains: map['max_domains'] as int,
      issuedAt: map['issued_at'] as DateTime,
      expiresAt: map['expires_at'] as DateTime,
      type: map['type'] as String,
      status: LicenseStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => LicenseStatus.active,
      ),
      stripeSubscriptionId: map['stripe_subscription_id'] as String?,
      stripeSubscriptionItemId: map['stripe_subscription_item_id'] as String?,
      boundInstanceId: map['bound_instance_id'] as String?,
      boundAt: map['bound_at'] as DateTime?,
      tier: map['tier'] as String? ?? 'professional',
      maxTenants: map['max_tenants'] as int? ?? 2,
      apiAccess: map['api_access'] as bool? ?? true,
    );
  }

  /// Update the subscription item ID for a license (used for Agency metered billing)
  Future<void> updateLicenseSubscriptionItem(String licenseId, String subscriptionItemId) async {
    await _connection.execute(
      Sql.named('''
        UPDATE licenses SET stripe_subscription_item_id = @item_id WHERE id = @id
      '''),
      parameters: {'id': licenseId, 'item_id': subscriptionItemId},
    );
  }

  /// Get all Agency licenses with active metered billing
  Future<List<License>> getActiveAgencyLicenses() async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM licenses
        WHERE tier = 'agency'
          AND status = 'active'
          AND stripe_subscription_item_id IS NOT NULL
        ORDER BY issued_at DESC
      '''),
    );
    return result.map(_licenseFromRow).toList();
  }

  /// Get all active licenses with Stripe subscriptions (for renewal notifications)
  Future<List<License>> getActiveSubscriptionLicenses() async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM licenses
        WHERE status = 'active'
          AND stripe_subscription_id IS NOT NULL
          AND type != 'free'
        ORDER BY expires_at ASC
      '''),
    );
    return result.map(_licenseFromRow).toList();
  }

  /// Check if renewal notification has been sent for a specific billing period
  Future<bool> hasRenewalNotificationBeenSent(String notificationKey) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT 1 FROM renewal_notifications WHERE notification_key = @key
      '''),
      parameters: {'key': notificationKey},
    );
    return result.isNotEmpty;
  }

  /// Mark renewal notification as sent
  Future<void> markRenewalNotificationSent(String notificationKey) async {
    await _connection.execute(
      Sql.named('''
        INSERT INTO renewal_notifications (notification_key, sent_at)
        VALUES (@key, @sent_at)
        ON CONFLICT (notification_key) DO NOTHING
      '''),
      parameters: {
        'key': notificationKey,
        'sent_at': DateTime.now(),
      },
    );
  }

  // ============== Instance Report Operations ==============

  /// Store phone-home report
  Future<InstanceReport> createInstanceReport({
    required String licenseId,
    required String instanceId,
    required int domainCount,
    required int totalRequests,
    required int totalBytesIn,
    required int totalBytesOut,
    List<DomainMetrics>? domains,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();

    await _connection.execute(
      Sql.named('''
        INSERT INTO instance_reports (id, license_id, instance_id, reported_at, domain_count, total_requests, total_bytes_in, total_bytes_out, domains)
        VALUES (@id, @license_id, @instance_id, @reported_at, @domain_count, @total_requests, @total_bytes_in, @total_bytes_out, @domains::jsonb)
      '''),
      parameters: {
        'id': id,
        'license_id': licenseId,
        'instance_id': instanceId,
        'reported_at': now,
        'domain_count': domainCount,
        'total_requests': totalRequests,
        'total_bytes_in': totalBytesIn,
        'total_bytes_out': totalBytesOut,
        'domains': domains?.map((d) => d.toJson()).toList(),
      },
    );

    return InstanceReport(
      id: id,
      licenseId: licenseId,
      instanceId: instanceId,
      reportedAt: now,
      domainCount: domainCount,
      totalRequests: totalRequests,
      totalBytesIn: totalBytesIn,
      totalBytesOut: totalBytesOut,
      domains: domains,
    );
  }

  /// Get latest report for a license
  Future<InstanceReport?> getLatestReport(String licenseId) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM instance_reports
        WHERE license_id = @license_id
        ORDER BY reported_at DESC
        LIMIT 1
      '''),
      parameters: {'license_id': licenseId},
    );

    if (result.isEmpty) return null;
    return _reportFromRow(result.first);
  }

  /// Get reports for analytics
  Future<List<InstanceReport>> getReports({
    String? licenseId,
    DateTime? since,
    int limit = 100,
  }) async {
    var query = 'SELECT * FROM instance_reports WHERE 1=1';
    final params = <String, dynamic>{'limit': limit};

    if (licenseId != null) {
      query += ' AND license_id = @license_id';
      params['license_id'] = licenseId;
    }

    if (since != null) {
      query += ' AND reported_at >= @since';
      params['since'] = since;
    }

    query += ' ORDER BY reported_at DESC LIMIT @limit';

    final result = await _connection.execute(
      Sql.named(query),
      parameters: params,
    );

    return result.map(_reportFromRow).toList();
  }

  InstanceReport _reportFromRow(ResultRow row) {
    final map = row.toColumnMap();
    final domainsJson = map['domains'] as List<dynamic>?;

    return InstanceReport(
      id: map['id'] as String,
      licenseId: map['license_id'] as String,
      instanceId: map['instance_id'] as String,
      reportedAt: map['reported_at'] as DateTime,
      domainCount: map['domain_count'] as int,
      totalRequests: map['total_requests'] as int,
      totalBytesIn: map['total_bytes_in'] as int,
      totalBytesOut: map['total_bytes_out'] as int,
      domains: domainsJson
          ?.map((d) => DomainMetrics.fromJson(d as Map<String, dynamic>))
          .toList(),
    );
  }

  // ============== Attack Report Operations ==============

  /// Store attack report from phone-home
  Future<AttackReport> createAttackReport({
    String? licenseId,
    required String instanceId,
    required int periodHours,
    required int botBlocked,
    required int wafBlocked,
    required int wafWarned,
    required int dosBlocked,
    required int dosThrottled,
    Map<String, int>? botByCategory,
    Map<String, int>? wafByCategory,
    List<AttackOrigin>? attackOrigins,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();

    await _connection.execute(
      Sql.named('''
        INSERT INTO attack_reports (id, license_id, instance_id, reported_at, period_hours,
          bot_blocked, waf_blocked, waf_warned, dos_blocked, dos_throttled,
          bot_by_category, waf_by_category, attack_origins)
        VALUES (@id, @license_id, @instance_id, @reported_at, @period_hours,
          @bot_blocked, @waf_blocked, @waf_warned, @dos_blocked, @dos_throttled,
          @bot_by_category::jsonb, @waf_by_category::jsonb, @attack_origins::jsonb)
      '''),
      parameters: {
        'id': id,
        'license_id': licenseId,
        'instance_id': instanceId,
        'reported_at': now,
        'period_hours': periodHours,
        'bot_blocked': botBlocked,
        'waf_blocked': wafBlocked,
        'waf_warned': wafWarned,
        'dos_blocked': dosBlocked,
        'dos_throttled': dosThrottled,
        'bot_by_category': botByCategory,
        'waf_by_category': wafByCategory,
        'attack_origins': attackOrigins?.map((o) => o.toJson()).toList(),
      },
    );

    return AttackReport(
      id: id,
      licenseId: licenseId,
      instanceId: instanceId,
      reportedAt: now,
      periodHours: periodHours,
      botBlocked: botBlocked,
      wafBlocked: wafBlocked,
      wafWarned: wafWarned,
      dosBlocked: dosBlocked,
      dosThrottled: dosThrottled,
      botByCategory: botByCategory,
      wafByCategory: wafByCategory,
      attackOrigins: attackOrigins,
    );
  }

  /// Get attack reports for dashboard
  Future<List<AttackReport>> getAttackReports({
    String? licenseId,
    DateTime? since,
    int limit = 100,
  }) async {
    var query = 'SELECT * FROM attack_reports WHERE 1=1';
    final params = <String, dynamic>{'limit': limit};

    if (licenseId != null) {
      query += ' AND license_id = @license_id';
      params['license_id'] = licenseId;
    }

    if (since != null) {
      query += ' AND reported_at >= @since';
      params['since'] = since;
    }

    query += ' ORDER BY reported_at DESC LIMIT @limit';

    final result = await _connection.execute(
      Sql.named(query),
      parameters: params,
    );

    return result.map(_attackReportFromRow).toList();
  }

  /// Get aggregated attack origins for map visualization
  Future<List<Map<String, dynamic>>> getAggregatedAttackOrigins({
    DateTime? since,
    int limit = 500,
  }) async {
    final params = <String, dynamic>{'limit': limit};
    var whereClause = '1=1';

    if (since != null) {
      whereClause = 'reported_at >= @since';
      params['since'] = since;
    }

    // Aggregate attack origins from all reports in time range
    final result = await _connection.execute(
      Sql.named('''
        SELECT
          origin->>'city' as city,
          origin->>'country' as country,
          (origin->>'lat')::float as lat,
          (origin->>'lon')::float as lon,
          SUM((origin->>'bot')::int) as bot_total,
          SUM((origin->>'waf')::int) as waf_total,
          SUM((origin->>'dos')::int) as dos_total
        FROM attack_reports,
             jsonb_array_elements(attack_origins) as origin
        WHERE $whereClause
        GROUP BY origin->>'city', origin->>'country', origin->>'lat', origin->>'lon'
        ORDER BY (SUM((origin->>'bot')::int) + SUM((origin->>'waf')::int) + SUM((origin->>'dos')::int)) DESC
        LIMIT @limit
      '''),
      parameters: params,
    );

    return result.map((row) {
      final map = row.toColumnMap();
      return {
        'city': map['city'] as String?,
        'country': map['country'] as String?,
        'lat': map['lat'] as double?,
        'lon': map['lon'] as double?,
        'bot': map['bot_total'] as int? ?? 0,
        'waf': map['waf_total'] as int? ?? 0,
        'dos': map['dos_total'] as int? ?? 0,
      };
    }).toList();
  }

  /// Get attack totals for dashboard stats
  Future<Map<String, dynamic>> getAttackStats({DateTime? since}) async {
    final params = <String, dynamic>{};
    var whereClause = '1=1';

    if (since != null) {
      whereClause = 'reported_at >= @since';
      params['since'] = since;
    }

    final result = await _connection.execute(
      Sql.named('''
        SELECT
          COALESCE(SUM(bot_blocked), 0) as total_bot_blocked,
          COALESCE(SUM(waf_blocked), 0) as total_waf_blocked,
          COALESCE(SUM(waf_warned), 0) as total_waf_warned,
          COALESCE(SUM(dos_blocked), 0) as total_dos_blocked,
          COALESCE(SUM(dos_throttled), 0) as total_dos_throttled,
          COUNT(*) as report_count
        FROM attack_reports
        WHERE $whereClause
      '''),
      parameters: params,
    );

    if (result.isEmpty) {
      return {
        'bot_blocked': 0,
        'waf_blocked': 0,
        'waf_warned': 0,
        'dos_blocked': 0,
        'dos_throttled': 0,
        'report_count': 0,
      };
    }

    final row = result.first.toColumnMap();
    return {
      'bot_blocked': row['total_bot_blocked'] ?? 0,
      'waf_blocked': row['total_waf_blocked'] ?? 0,
      'waf_warned': row['total_waf_warned'] ?? 0,
      'dos_blocked': row['total_dos_blocked'] ?? 0,
      'dos_throttled': row['total_dos_throttled'] ?? 0,
      'report_count': row['report_count'] ?? 0,
    };
  }

  AttackReport _attackReportFromRow(ResultRow row) {
    final map = row.toColumnMap();
    final botByCategoryJson = map['bot_by_category'] as Map<String, dynamic>?;
    final wafByCategoryJson = map['waf_by_category'] as Map<String, dynamic>?;
    final attackOriginsJson = map['attack_origins'] as List<dynamic>?;

    return AttackReport(
      id: map['id'] as String,
      licenseId: map['license_id'] as String?,
      instanceId: map['instance_id'] as String,
      reportedAt: map['reported_at'] as DateTime,
      periodHours: map['period_hours'] as int? ?? 1,
      botBlocked: map['bot_blocked'] as int? ?? 0,
      wafBlocked: map['waf_blocked'] as int? ?? 0,
      wafWarned: map['waf_warned'] as int? ?? 0,
      dosBlocked: map['dos_blocked'] as int? ?? 0,
      dosThrottled: map['dos_throttled'] as int? ?? 0,
      botByCategory: botByCategoryJson?.map((k, v) => MapEntry(k, v as int)),
      wafByCategory: wafByCategoryJson?.map((k, v) => MapEntry(k, v as int)),
      attackOrigins: attackOriginsJson
          ?.map((o) => AttackOrigin.fromJson(o as Map<String, dynamic>))
          .toList(),
    );
  }

  // ============== Analytics ==============

  /// Get aggregated analytics for developer dashboard
  Future<Map<String, dynamic>> getAnalytics() async {
    final result = await _connection.execute('''
      SELECT
        COUNT(*) FILTER (WHERE status = 'active') as active_licenses,
        COUNT(*) FILTER (WHERE status = 'expired') as expired_licenses,
        COUNT(*) FILTER (WHERE type = 'trial') as trial_licenses,
        SUM(max_domains) as total_domains_licensed,
        COUNT(DISTINCT customer_id) as total_customers
      FROM licenses
    ''');

    if (result.isEmpty) {
      return {
        'active_licenses': 0,
        'expired_licenses': 0,
        'trial_licenses': 0,
        'total_domains_licensed': 0,
        'total_customers': 0,
      };
    }

    final row = result.first.toColumnMap();
    return {
      'active_licenses': row['active_licenses'] ?? 0,
      'expired_licenses': row['expired_licenses'] ?? 0,
      'trial_licenses': row['trial_licenses'] ?? 0,
      'total_domains_licensed': row['total_domains_licensed'] ?? 0,
      'total_customers': row['total_customers'] ?? 0,
    };
  }

  // ============== Developer Operations ==============

  /// Get all customers (for developer dashboard)
  Future<List<Customer>> getAllCustomers({int limit = 100, int offset = 0}) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT * FROM customers
        ORDER BY created_at DESC
        LIMIT @limit OFFSET @offset
      '''),
      parameters: {'limit': limit, 'offset': offset},
    );

    return result.map(_customerFromRow).toList();
  }

  /// Get total customer count
  Future<int> getCustomerCount() async {
    final result = await _connection.execute('SELECT COUNT(*) as count FROM customers');
    if (result.isEmpty) return 0;
    return result.first.toColumnMap()['count'] as int;
  }

  /// Get total license count
  Future<int> getLicenseCount() async {
    final result = await _connection.execute('SELECT COUNT(*) as count FROM licenses');
    if (result.isEmpty) return 0;
    return result.first.toColumnMap()['count'] as int;
  }

  /// Search licenses by customer email or license ID
  /// Includes tier info and latest usage data from instance reports
  Future<List<Map<String, dynamic>>> searchLicensesWithCustomer({
    String? query,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var sql = '''
      SELECT l.*, c.email as customer_email,
             r.domain_count as domains_used,
             r.reported_at as last_report_at
      FROM licenses l
      JOIN customers c ON l.customer_id = c.id
      LEFT JOIN LATERAL (
        SELECT domain_count, reported_at
        FROM instance_reports ir
        WHERE ir.license_id = l.id
        ORDER BY reported_at DESC
        LIMIT 1
      ) r ON true
      WHERE 1=1
    ''';
    final params = <String, dynamic>{'limit': limit, 'offset': offset};

    if (query != null && query.isNotEmpty) {
      sql += ' AND (c.email ILIKE @query OR l.id::text ILIKE @query)';
      params['query'] = '%$query%';
    }

    if (status != null && status.isNotEmpty) {
      sql += ' AND l.status = @status';
      params['status'] = status;
    }

    sql += ' ORDER BY l.issued_at DESC LIMIT @limit OFFSET @offset';

    final result = await _connection.execute(
      Sql.named(sql),
      parameters: params,
    );

    return result.map((row) {
      final map = row.toColumnMap();
      return {
        'id': map['id'],
        'customer_id': map['customer_id'],
        'customer_email': map['customer_email'],
        'license_key': map['license_key'],
        'max_domains': map['max_domains'],
        'max_tenants': map['max_tenants'] ?? 2,
        'tier': map['tier'] ?? 'professional',
        'api_access': map['api_access'] ?? true,
        'issued_at': (map['issued_at'] as DateTime).toIso8601String(),
        'expires_at': (map['expires_at'] as DateTime).toIso8601String(),
        'type': map['type'],
        'status': map['status'],
        'bound_instance_id': map['bound_instance_id'],
        'bound_at': (map['bound_at'] as DateTime?)?.toIso8601String(),
        'domains_used': map['domains_used'] as int?,
        // Note: tenants_used not tracked in instance_reports, only domains
        'last_report_at': (map['last_report_at'] as DateTime?)?.toIso8601String(),
      };
    }).toList();
  }

  /// Get usage analytics from phone-home reports
  Future<Map<String, dynamic>> getUsageAnalytics({DateTime? since}) async {
    final params = <String, dynamic>{};
    var whereClause = '';

    if (since != null) {
      whereClause = 'WHERE reported_at >= @since';
      params['since'] = since;
    }

    // Get aggregated usage data
    final usageResult = await _connection.execute(
      Sql.named('''
        SELECT
          COUNT(DISTINCT instance_id) as active_instances,
          SUM(domain_count) as domains_in_use,
          SUM(total_requests) as total_requests,
          SUM(total_bytes_in) as total_bytes_in,
          SUM(total_bytes_out) as total_bytes_out
        FROM (
          SELECT DISTINCT ON (instance_id)
            instance_id, domain_count, total_requests, total_bytes_in, total_bytes_out
          FROM instance_reports
          $whereClause
          ORDER BY instance_id, reported_at DESC
        ) latest_reports
      '''),
      parameters: params,
    );

    if (usageResult.isEmpty) {
      return {
        'active_instances': 0,
        'domains_in_use': 0,
        'total_requests': 0,
        'total_bytes_in': 0,
        'total_bytes_out': 0,
      };
    }

    final row = usageResult.first.toColumnMap();
    return {
      'active_instances': row['active_instances'] ?? 0,
      'domains_in_use': row['domains_in_use'] ?? 0,
      'total_requests': row['total_requests'] ?? 0,
      'total_bytes_in': row['total_bytes_in'] ?? 0,
      'total_bytes_out': row['total_bytes_out'] ?? 0,
    };
  }

  /// Get license with customer info
  Future<Map<String, dynamic>?> getLicenseWithCustomer(String licenseId) async {
    final result = await _connection.execute(
      Sql.named('''
        SELECT l.*, c.email as customer_email
        FROM licenses l
        JOIN customers c ON l.customer_id = c.id
        WHERE l.id = @id
      '''),
      parameters: {'id': licenseId},
    );

    if (result.isEmpty) return null;

    final map = result.first.toColumnMap();
    return {
      'id': map['id'],
      'customer_id': map['customer_id'],
      'customer_email': map['customer_email'],
      'license_key': map['license_key'],
      'max_domains': map['max_domains'],
      'issued_at': (map['issued_at'] as DateTime).toIso8601String(),
      'expires_at': (map['expires_at'] as DateTime).toIso8601String(),
      'type': map['type'],
      'status': map['status'],
      'bound_instance_id': map['bound_instance_id'],
      'bound_at': (map['bound_at'] as DateTime?)?.toIso8601String(),
    };
  }

  /// Revoke a license
  Future<void> revokeLicense(String licenseId) async {
    await _connection.execute(
      Sql.named('UPDATE licenses SET status = @status WHERE id = @id'),
      parameters: {'id': licenseId, 'status': LicenseStatus.revoked.name},
    );
  }

  /// Get expiring licenses (within days)
  Future<List<Map<String, dynamic>>> getExpiringLicenses(int days) async {
    final expiryDate = DateTime.now().add(Duration(days: days));

    final result = await _connection.execute(
      Sql.named('''
        SELECT l.*, c.email as customer_email
        FROM licenses l
        JOIN customers c ON l.customer_id = c.id
        WHERE l.status = 'active'
        AND l.expires_at <= @expiry_date
        AND l.expires_at > NOW()
        ORDER BY l.expires_at ASC
      '''),
      parameters: {'expiry_date': expiryDate},
    );

    return result.map((row) {
      final map = row.toColumnMap();
      return {
        'id': map['id'],
        'customer_id': map['customer_id'],
        'customer_email': map['customer_email'],
        'max_domains': map['max_domains'],
        'expires_at': (map['expires_at'] as DateTime).toIso8601String(),
        'type': map['type'],
      };
    }).toList();
  }

  // ============== Early Access Signups ==============

  /// Store an early access signup email
  Future<void> storeEarlyAccessSignup(String email) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();

    await _connection.execute(
      Sql.named('''
        INSERT INTO early_access_signups (id, email, created_at)
        VALUES (@id, @email, @created_at)
        ON CONFLICT (email) DO NOTHING
      '''),
      parameters: {
        'id': id,
        'email': email,
        'created_at': now,
      },
    );
  }
}
