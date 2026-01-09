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
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  int get daysUntilExpiry {
    final remaining = expiresAt.difference(DateTime.now());
    return remaining.inDays;
  }

  bool get isBound => boundInstanceId != null;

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
