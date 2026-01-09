import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// API service for communicating with the Yaimbo License Portal backend
class ApiService {
  final String baseUrl;
  String? _token;

  ApiService({required this.baseUrl});

  /// Set auth token
  void setToken(String? token) {
    _token = token;
  }

  /// Get current token
  String? get token => _token;

  /// Load token from storage
  Future<void> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('auth_token');
  }

  /// Save token to storage
  Future<void> saveToken(String token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
  }

  /// Clear token from storage
  Future<void> clearToken() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
  }

  // ============== Auth API ==============

  /// Register new customer
  Future<AuthResponse> register({
    required String email,
    required String password,
  }) async {
    final response = await _post('/api/auth/register', {
      'email': email,
      'password': password,
    });

    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final authResponse = AuthResponse.fromJson(data);
      if (authResponse.token != null) {
        await saveToken(authResponse.token!);
      }
      return authResponse;
    }

    throw ApiException.fromResponse(response);
  }

  /// Login customer
  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final response = await _post('/api/auth/login', {
      'email': email,
      'password': password,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final authResponse = AuthResponse.fromJson(data);
      if (authResponse.token != null) {
        await saveToken(authResponse.token!);
      }
      return authResponse;
    }

    // Handle 403 for unverified email
    if (response.statusCode == 403) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['verification_required'] == true) {
        return AuthResponse(
          success: false,
          verificationRequired: true,
          email: data['email'] as String?,
          error: data['error'] as String?,
        );
      }
    }

    throw ApiException.fromResponse(response);
  }

  /// Verify email with token
  Future<AuthResponse> verifyEmail(String token) async {
    final response = await _post('/api/auth/verify-email', {
      'token': token,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final authResponse = AuthResponse.fromJson(data);
      if (authResponse.token != null) {
        await saveToken(authResponse.token!);
      }
      return authResponse;
    }

    throw ApiException.fromResponse(response);
  }

  /// Resend verification email
  Future<void> resendVerificationEmail(String email) async {
    final response = await _post('/api/auth/resend-verification', {
      'email': email,
    });

    if (response.statusCode == 200) {
      return;
    }

    throw ApiException.fromResponse(response);
  }

  /// Check if email is verified
  Future<bool> checkVerificationStatus(String email) async {
    final response = await _post('/api/auth/check-verification', {
      'email': email,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['verified'] as bool? ?? false;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get current user info
  Future<UserInfo> getCurrentUser() async {
    final response = await _get('/api/auth/me');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return UserInfo.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Refresh auth token
  Future<String> refreshToken() async {
    final response = await _post('/api/auth/refresh', {});

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final newToken = data['token'] as String;
      await saveToken(newToken);
      return newToken;
    }

    throw ApiException.fromResponse(response);
  }

  /// Logout
  Future<void> logout() async {
    await clearToken();
  }

  /// Delete current user's account
  Future<void> deleteAccount() async {
    final response = await _delete('/api/auth/me');

    if (response.statusCode == 200) {
      await clearToken();
      return;
    }

    throw ApiException.fromResponse(response);
  }

  // ============== License API ==============

  /// Get all licenses for current user
  Future<List<License>> getLicenses() async {
    final response = await _get('/api/auth/me');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final licenses = data['licenses'] as List<dynamic>? ?? [];
      return licenses.map((l) => License.fromJson(l as Map<String, dynamic>)).toList();
    }

    throw ApiException.fromResponse(response);
  }

  /// Get license by ID
  Future<License> getLicense(String id) async {
    final response = await _get('/api/licenses/$id/status');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return License.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Download license key
  Future<LicenseDownload> downloadLicense(String id) async {
    final response = await _get('/api/licenses/$id/download');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseDownload.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Release license binding
  Future<void> releaseLicense(String id) async {
    final response = await _post('/api/licenses/$id/release', {});

    if (response.statusCode != 200) {
      throw ApiException.fromResponse(response);
    }
  }

  /// Upgrade license to a higher tier
  Future<LicenseUpdateResult> upgradeLicense(
    String id, {
    required String tier,
    bool yearly = false,
  }) async {
    final response = await _post('/api/licenses/$id/upgrade', {
      'tier': tier,
      'yearly': yearly,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseUpdateResult.fromJson(data);
    }

    // Try to parse error response
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseUpdateResult(
        success: false,
        error: data['error'] as String? ?? 'Upgrade failed',
      );
    } catch (_) {
      throw ApiException.fromResponse(response);
    }
  }

  /// Downgrade license to a lower tier
  Future<LicenseUpdateResult> downgradeLicense(
    String id, {
    required String tier,
    bool yearly = false,
  }) async {
    final response = await _post('/api/licenses/$id/downgrade', {
      'tier': tier,
      'yearly': yearly,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseUpdateResult.fromJson(data);
    }

    // Try to parse error response
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseUpdateResult(
        success: false,
        error: data['error'] as String? ?? 'Downgrade failed',
      );
    } catch (_) {
      throw ApiException.fromResponse(response);
    }
  }

  /// Cancel license subscription (keeps valid until period end)
  Future<LicenseCancelResult> cancelLicense(String id) async {
    final response = await _post('/api/licenses/$id/cancel', {});

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseCancelResult.fromJson(data);
    }

    // Try to parse error response
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseCancelResult(
        success: false,
        error: data['error'] as String? ?? 'Cancel failed',
      );
    } catch (_) {
      throw ApiException.fromResponse(response);
    }
  }

  // ============== Stripe API ==============

  /// Get Stripe publishable key
  Future<String> getStripeConfig() async {
    final response = await _get('/api/stripe/config');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['publishable_key'] as String;
    }

    throw ApiException.fromResponse(response);
  }

  /// Create a Stripe checkout session for subscription
  Future<CheckoutSession> createCheckoutSession({
    required String tier,
    required bool yearly,
  }) async {
    final response = await _post('/api/stripe/checkout', {
      'tier': tier,
      'yearly': yearly,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return CheckoutSession.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Get checkout session status
  Future<CheckoutStatus> getCheckoutStatus(String sessionId) async {
    final response = await _get('/api/stripe/checkout/$sessionId');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return CheckoutStatus.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Create a Stripe billing portal session
  Future<String> createBillingPortalSession() async {
    final response = await _post('/api/stripe/portal', {});

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['portal_url'] as String;
    }

    throw ApiException.fromResponse(response);
  }

  // ============== Public API ==============

  /// Get public key for license verification
  Future<String> getPublicKey() async {
    final response = await _get('/api/public-key');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['public_key'] as String;
    }

    throw ApiException.fromResponse(response);
  }

  /// Verify license key
  Future<LicenseVerification> verifyLicense(String licenseKey) async {
    final response = await _post('/api/licenses/verify', {
      'license_key': licenseKey,
    });

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return LicenseVerification.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Check API status
  Future<bool> checkStatus() async {
    try {
      final response = await _get('/api/status');
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  // ============== Developer API ==============

  /// Get developer dashboard overview
  Future<Map<String, dynamic>> getDeveloperOverview() async {
    final response = await _get('/api/dev/overview');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get all licenses (developer)
  Future<Map<String, dynamic>> getDeveloperLicenses({
    String? query,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var path = '/api/dev/licenses?limit=$limit&offset=$offset';
    if (query != null && query.isNotEmpty) {
      path += '&q=${Uri.encodeComponent(query)}';
    }
    if (status != null && status.isNotEmpty) {
      path += '&status=${Uri.encodeComponent(status)}';
    }

    final response = await _get(path);

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get license details (developer)
  Future<Map<String, dynamic>> getDeveloperLicenseDetails(String id) async {
    final response = await _get('/api/dev/licenses/$id');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get all customers (developer)
  Future<Map<String, dynamic>> getDeveloperCustomers({
    int limit = 50,
    int offset = 0,
  }) async {
    final response = await _get('/api/dev/customers?limit=$limit&offset=$offset');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get customer details (developer)
  Future<Map<String, dynamic>> getDeveloperCustomerDetails(String id) async {
    final response = await _get('/api/dev/customers/$id');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get analytics (developer)
  Future<Map<String, dynamic>> getDeveloperAnalytics({String period = '7d'}) async {
    final response = await _get('/api/dev/analytics?period=$period');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get license analytics (developer)
  Future<Map<String, dynamic>> getDeveloperLicenseAnalytics(String licenseId, {String period = '7d'}) async {
    final response = await _get('/api/dev/analytics/$licenseId?period=$period');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Generate a new license (developer)
  /// Uses tier system: free, personal, professional, business, agency
  Future<Map<String, dynamic>> generateLicense({
    required String email,
    required String tier,
    required String licenseType,
    int? expiresInDays,
    bool sendEmail = true,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'tier': tier,
      'license_type': licenseType,
      'send_email': sendEmail,
    };
    if (expiresInDays != null) {
      body['expires_in_days'] = expiresInDays;
    }

    final response = await _post('/api/dev/licenses', body);

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Revoke a license (developer)
  Future<void> revokeLicense(String id) async {
    final response = await _delete('/api/dev/licenses/$id');

    if (response.statusCode != 200) {
      throw ApiException.fromResponse(response);
    }
  }

  /// Force release license binding (developer)
  Future<void> forceReleaseLicense(String id) async {
    final response = await _post('/api/dev/licenses/$id/release', {});

    if (response.statusCode != 200) {
      throw ApiException.fromResponse(response);
    }
  }

  /// Update a license (developer)
  Future<Map<String, dynamic>> updateLicense(String id, Map<String, dynamic> updates) async {
    final response = await _put('/api/dev/licenses/$id', updates);

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  // ============== Attack Map API ==============

  /// Get public attack map data (no auth required)
  Future<AttackMapData> getPublicAttackMap({String timeRange = '24h'}) async {
    final response = await _get('/api/public/attacks/map?range=$timeRange');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AttackMapData.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Get public attack stats (no auth required)
  Future<AttackStats> getPublicAttackStats() async {
    final response = await _get('/api/public/attacks/stats');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AttackStats.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Get developer attack summary
  Future<Map<String, dynamic>> getDevAttackSummary({String timeRange = '24h'}) async {
    final response = await _get('/api/dev/attacks/summary?range=$timeRange');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  /// Get developer attack map data with customer attribution
  Future<AttackMapData> getDevAttackMap({String timeRange = '24h'}) async {
    final response = await _get('/api/dev/attacks/map?range=$timeRange');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AttackMapData.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Get developer attack timeline
  Future<List<Map<String, dynamic>>> getDevAttackTimeline({String timeRange = '24h'}) async {
    final response = await _get('/api/dev/attacks/timeline?range=$timeRange');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final timeline = data['timeline'] as List<dynamic>? ?? [];
      return timeline.map((e) => e as Map<String, dynamic>).toList();
    }

    throw ApiException.fromResponse(response);
  }

  /// Get developer attack flows for visualization
  Future<AttackMapData> getDevAttackFlows({String timeRange = '24h'}) async {
    final response = await _get('/api/dev/attacks/flows?range=$timeRange');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AttackMapData.fromJson(data);
    }

    throw ApiException.fromResponse(response);
  }

  /// Get attacks for a specific license
  Future<Map<String, dynamic>> getDevLicenseAttacks(String licenseId, {String timeRange = '24h'}) async {
    final response = await _get('/api/dev/attacks/license/$licenseId?range=$timeRange');

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    throw ApiException.fromResponse(response);
  }

  // ============== HTTP Helpers ==============

  Future<http.Response> _get(String path) async {
    final uri = Uri.parse('$baseUrl$path');
    return http.get(uri, headers: _headers);
  }

  Future<http.Response> _post(String path, Map<String, dynamic> body) async {
    final uri = Uri.parse('$baseUrl$path');
    return http.post(
      uri,
      headers: _headers,
      body: jsonEncode(body),
    );
  }

  Future<http.Response> _delete(String path) async {
    final uri = Uri.parse('$baseUrl$path');
    return http.delete(uri, headers: _headers);
  }

  Future<http.Response> _put(String path, Map<String, dynamic> body) async {
    final uri = Uri.parse('$baseUrl$path');
    return http.put(
      uri,
      headers: _headers,
      body: jsonEncode(body),
    );
  }

  Map<String, String> get _headers {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (_token != null) {
      headers['Authorization'] = 'Bearer $_token';
    }

    return headers;
  }
}

/// API exception with error details
class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException({required this.statusCode, required this.message});

  factory ApiException.fromResponse(http.Response response) {
    String message;
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      message = data['error'] as String? ?? 'Unknown error';
    } catch (e) {
      message = response.body.isNotEmpty ? response.body : 'Unknown error';
    }

    return ApiException(statusCode: response.statusCode, message: message);
  }

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Auth response from login/register
class AuthResponse {
  final bool success;
  final Customer? customer;
  final String? token;
  final String? error;
  final bool verificationRequired;
  final String? email;
  final String? message;

  AuthResponse({
    required this.success,
    this.customer,
    this.token,
    this.error,
    this.verificationRequired = false,
    this.email,
    this.message,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      success: json['success'] as bool? ?? false,
      customer: json['customer'] != null
          ? Customer.fromJson(json['customer'] as Map<String, dynamic>)
          : null,
      token: json['token'] as String?,
      error: json['error'] as String?,
      verificationRequired: json['verification_required'] as bool? ?? false,
      email: json['email'] as String?,
      message: json['message'] as String?,
    );
  }
}

/// Customer model
class Customer {
  final String id;
  final String email;
  final DateTime createdAt;
  final bool isDeveloper;

  Customer({
    required this.id,
    required this.email,
    required this.createdAt,
    this.isDeveloper = false,
  });

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id'] as String,
      email: json['email'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      isDeveloper: json['is_developer'] as bool? ?? false,
    );
  }
}

/// User info with licenses
class UserInfo {
  final Customer customer;
  final List<License> licenses;

  UserInfo({required this.customer, required this.licenses});

  factory UserInfo.fromJson(Map<String, dynamic> json) {
    final customer = Customer.fromJson(json['customer'] as Map<String, dynamic>);
    final licensesJson = json['licenses'] as List<dynamic>? ?? [];
    final licenses = licensesJson
        .map((l) => License.fromJson(l as Map<String, dynamic>))
        .toList();

    return UserInfo(customer: customer, licenses: licenses);
  }
}

/// License model
class License {
  final String id;
  final String? customerId;
  final String? licenseKey;
  final int maxDomains;
  final DateTime? issuedAt;
  final DateTime expiresAt;
  final String type;
  final String status;
  final String? boundInstanceId;
  final DateTime? boundAt;
  final String tier;
  final int maxTenants;
  final bool apiAccess;
  final String? stripeSubscriptionId;
  final bool cancelAtPeriodEnd;
  final DateTime? cancelsAt;

  License({
    required this.id,
    this.customerId,
    this.licenseKey,
    required this.maxDomains,
    this.issuedAt,
    required this.expiresAt,
    required this.type,
    required this.status,
    this.boundInstanceId,
    this.boundAt,
    this.tier = 'free',
    this.maxTenants = 1,
    this.apiAccess = false,
    this.stripeSubscriptionId,
    this.cancelAtPeriodEnd = false,
    this.cancelsAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  int get daysUntilExpiry {
    final remaining = expiresAt.difference(DateTime.now());
    return remaining.inDays;
  }

  bool get isBound => boundInstanceId != null;

  /// Whether this license has an active paid subscription
  bool get hasSubscription => stripeSubscriptionId != null;

  /// Whether the subscription is scheduled to cancel at period end
  bool get isCancelledAtPeriodEnd => cancelAtPeriodEnd && cancelsAt != null;

  /// Whether this license can be upgraded (not at max tier)
  bool get canUpgrade => status == 'active' && _getTierRank(tier) < 4;

  /// Whether this license can be downgraded (has subscription and not at min tier)
  bool get canDowngrade =>
      status == 'active' &&
      hasSubscription &&
      _getTierRank(tier) > 0 &&
      !cancelAtPeriodEnd;

  /// Whether this license subscription can be cancelled
  bool get canCancel =>
      status == 'active' && hasSubscription && !cancelAtPeriodEnd;

  static int _getTierRank(String tier) {
    switch (tier) {
      case 'free': return 0;
      case 'personal': return 1;
      case 'professional': return 2;
      case 'business': return 3;
      case 'agency': return 4;
      default: return 0;
    }
  }

  factory License.fromJson(Map<String, dynamic> json) {
    return License(
      id: json['id'] as String? ?? json['license_id'] as String,
      customerId: json['customer_id'] as String?,
      licenseKey: json['license_key'] as String?,
      maxDomains: json['max_domains'] as int? ?? 0,
      issuedAt: json['issued_at'] != null
          ? DateTime.parse(json['issued_at'] as String)
          : null,
      expiresAt: DateTime.parse(json['expires_at'] as String),
      type: json['type'] as String? ?? 'unknown',
      status: json['status'] as String? ?? 'unknown',
      boundInstanceId: json['bound_instance_id'] as String?,
      boundAt: json['bound_at'] != null
          ? DateTime.parse(json['bound_at'] as String)
          : null,
      tier: json['tier'] as String? ?? 'free',
      maxTenants: json['max_tenants'] as int? ?? 1,
      apiAccess: json['api_access'] as bool? ?? false,
      stripeSubscriptionId: json['stripe_subscription_id'] as String?,
      cancelAtPeriodEnd: json['cancel_at_period_end'] as bool? ?? false,
      cancelsAt: json['cancels_at'] != null
          ? DateTime.parse(json['cancels_at'] as String)
          : null,
    );
  }
}

/// License update result (for upgrade/downgrade operations)
class LicenseUpdateResult {
  final bool success;
  final License? license;
  final String? checkoutUrl;
  final String? sessionId;
  final bool requiresCheckout;
  final String? message;
  final String? error;

  LicenseUpdateResult({
    required this.success,
    this.license,
    this.checkoutUrl,
    this.sessionId,
    this.requiresCheckout = false,
    this.message,
    this.error,
  });

  factory LicenseUpdateResult.fromJson(Map<String, dynamic> json) {
    return LicenseUpdateResult(
      success: json['success'] as bool? ?? false,
      license: json['license'] != null
          ? License.fromJson(json['license'] as Map<String, dynamic>)
          : null,
      checkoutUrl: json['checkout_url'] as String?,
      sessionId: json['session_id'] as String?,
      requiresCheckout: json['requires_checkout'] as bool? ?? false,
      message: json['message'] as String?,
      error: json['error'] as String?,
    );
  }
}

/// License cancel result
class LicenseCancelResult {
  final bool success;
  final DateTime? cancelsAt;
  final String? message;
  final String? error;

  LicenseCancelResult({
    required this.success,
    this.cancelsAt,
    this.message,
    this.error,
  });

  factory LicenseCancelResult.fromJson(Map<String, dynamic> json) {
    return LicenseCancelResult(
      success: json['success'] as bool? ?? false,
      cancelsAt: json['cancels_at'] != null
          ? DateTime.parse(json['cancels_at'] as String)
          : null,
      message: json['message'] as String?,
      error: json['error'] as String?,
    );
  }
}

/// License download response
class LicenseDownload {
  final String licenseId;
  final String licenseKey;
  final String status;
  final int maxDomains;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String type;

  LicenseDownload({
    required this.licenseId,
    required this.licenseKey,
    required this.status,
    required this.maxDomains,
    required this.issuedAt,
    required this.expiresAt,
    required this.type,
  });

  factory LicenseDownload.fromJson(Map<String, dynamic> json) {
    return LicenseDownload(
      licenseId: json['license_id'] as String,
      licenseKey: json['license_key'] as String,
      status: json['status'] as String,
      maxDomains: json['max_domains'] as int,
      issuedAt: DateTime.parse(json['issued_at'] as String),
      expiresAt: DateTime.parse(json['expires_at'] as String),
      type: json['type'] as String,
    );
  }
}

/// License verification result
class LicenseVerification {
  final bool valid;
  final String? error;
  final Map<String, dynamic>? payload;

  LicenseVerification({
    required this.valid,
    this.error,
    this.payload,
  });

  factory LicenseVerification.fromJson(Map<String, dynamic> json) {
    return LicenseVerification(
      valid: json['valid'] as bool? ?? false,
      error: json['error'] as String?,
      payload: json['payload'] as Map<String, dynamic>?,
    );
  }
}

/// Checkout session response
class CheckoutSession {
  final String sessionId;
  final String url;

  CheckoutSession({
    required this.sessionId,
    required this.url,
  });

  factory CheckoutSession.fromJson(Map<String, dynamic> json) {
    return CheckoutSession(
      sessionId: json['session_id'] as String,
      url: json['checkout_url'] as String,
    );
  }
}

/// Checkout status response
class CheckoutStatus {
  final String sessionId;
  final String status;
  final String? customerEmail;
  final String? tier;
  final String? licenseId;

  CheckoutStatus({
    required this.sessionId,
    required this.status,
    this.customerEmail,
    this.tier,
    this.licenseId,
  });

  factory CheckoutStatus.fromJson(Map<String, dynamic> json) {
    return CheckoutStatus(
      sessionId: json['session_id'] as String,
      status: json['status'] as String,
      customerEmail: json['customer_email'] as String?,
      tier: json['tier'] as String?,
      licenseId: json['license_id'] as String?,
    );
  }

  bool get isComplete => status == 'complete';
  bool get isPending => status == 'open' || status == 'pending';
  bool get isExpired => status == 'expired';
}

/// Attack flow from origin to destination
class AttackFlow {
  final AttackOrigin origin;
  final AttackDestination destination;
  final int volume;
  final int bot;
  final int waf;
  final int dos;

  AttackFlow({
    required this.origin,
    required this.destination,
    required this.volume,
    required this.bot,
    required this.waf,
    required this.dos,
  });

  factory AttackFlow.fromJson(Map<String, dynamic> json) {
    return AttackFlow(
      origin: AttackOrigin.fromJson(json['origin'] as Map<String, dynamic>),
      destination: AttackDestination.fromJson(json['destination'] as Map<String, dynamic>),
      volume: json['volume'] as int? ?? 0,
      bot: json['bot'] as int? ?? 0,
      waf: json['waf'] as int? ?? 0,
      dos: json['dos'] as int? ?? 0,
    );
  }
}

/// Attack origin location (city-level)
class AttackOrigin {
  final String city;
  final String country;
  final double lat;
  final double lon;
  final int total;
  final int? bot;
  final int? waf;
  final int? dos;

  AttackOrigin({
    required this.city,
    required this.country,
    required this.lat,
    required this.lon,
    this.total = 0,
    this.bot,
    this.waf,
    this.dos,
  });

  factory AttackOrigin.fromJson(Map<String, dynamic> json) {
    return AttackOrigin(
      city: json['city'] as String? ?? 'Unknown',
      country: json['country'] as String? ?? 'XX',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
      total: json['total'] as int? ?? 0,
      bot: json['bot'] as int?,
      waf: json['waf'] as int?,
      dos: json['dos'] as int?,
    );
  }
}

/// Attack destination (cloud region)
class AttackDestination {
  final String region;
  final String name;
  final double lat;
  final double lon;
  final int total;

  AttackDestination({
    required this.region,
    required this.name,
    required this.lat,
    required this.lon,
    this.total = 0,
  });

  factory AttackDestination.fromJson(Map<String, dynamic> json) {
    return AttackDestination(
      region: json['region'] as String? ?? 'unknown',
      name: json['name'] as String? ?? 'Unknown',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
      total: json['total'] as int? ?? 0,
    );
  }
}

/// Attack time period
class AttackPeriod {
  final DateTime start;
  final DateTime end;

  AttackPeriod({required this.start, required this.end});

  factory AttackPeriod.fromJson(Map<String, dynamic> json) {
    return AttackPeriod(
      start: DateTime.tryParse(json['start'] as String? ?? '') ?? DateTime.now().subtract(const Duration(days: 1)),
      end: DateTime.tryParse(json['end'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// Attack totals
class AttackTotals {
  final int attacks;
  final int bot;
  final int waf;
  final int dos;

  AttackTotals({
    this.attacks = 0,
    this.bot = 0,
    this.waf = 0,
    this.dos = 0,
  });

  factory AttackTotals.fromJson(Map<String, dynamic> json) {
    return AttackTotals(
      attacks: json['attacks'] as int? ?? 0,
      bot: json['bot'] as int? ?? 0,
      waf: json['waf'] as int? ?? 0,
      dos: json['dos'] as int? ?? 0,
    );
  }
}

/// Public attack stats
class AttackStats {
  final int totalAttacks;
  final int attacksToday;
  final int attacksThisWeek;
  final int attacksThisMonth;
  final int uniqueOrigins;
  final Map<String, int> byCategory;

  AttackStats({
    this.totalAttacks = 0,
    this.attacksToday = 0,
    this.attacksThisWeek = 0,
    this.attacksThisMonth = 0,
    this.uniqueOrigins = 0,
    this.byCategory = const {},
  });

  factory AttackStats.fromJson(Map<String, dynamic> json) {
    final byCategoryJson = json['by_category'] as Map<String, dynamic>? ?? {};
    final byCategory = byCategoryJson.map((k, v) => MapEntry(k, v as int? ?? 0));

    return AttackStats(
      totalAttacks: json['total_attacks'] as int? ?? 0,
      attacksToday: json['attacks_today'] as int? ?? 0,
      attacksThisWeek: json['attacks_this_week'] as int? ?? 0,
      attacksThisMonth: json['attacks_this_month'] as int? ?? 0,
      uniqueOrigins: json['unique_origins'] as int? ?? 0,
      byCategory: byCategory,
    );
  }
}

/// Attack map data combining flows, origins, destinations, and totals
class AttackMapData {
  final List<AttackFlow> flows;
  final List<AttackOrigin> origins;
  final List<AttackDestination> destinations;
  final AttackPeriod period;
  final AttackTotals totals;

  AttackMapData({
    this.flows = const [],
    this.origins = const [],
    this.destinations = const [],
    required this.period,
    required this.totals,
  });

  factory AttackMapData.fromJson(Map<String, dynamic> json) {
    final flowsJson = json['flows'] as List<dynamic>? ?? [];
    final originsJson = json['origins'] as List<dynamic>? ?? [];
    final destinationsJson = json['destinations'] as List<dynamic>? ?? [];

    return AttackMapData(
      flows: flowsJson
          .map((e) => AttackFlow.fromJson(e as Map<String, dynamic>))
          .toList(),
      origins: originsJson
          .map((e) => AttackOrigin.fromJson(e as Map<String, dynamic>))
          .toList(),
      destinations: destinationsJson
          .map((e) => AttackDestination.fromJson(e as Map<String, dynamic>))
          .toList(),
      period: json['period'] != null
          ? AttackPeriod.fromJson(json['period'] as Map<String, dynamic>)
          : AttackPeriod(
              start: DateTime.now().subtract(const Duration(days: 1)),
              end: DateTime.now(),
            ),
      totals: json['totals'] != null
          ? AttackTotals.fromJson(json['totals'] as Map<String, dynamic>)
          : AttackTotals(),
    );
  }
}
