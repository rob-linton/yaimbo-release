import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  final String baseUrl;
  String? _token;

  ApiClient({required this.baseUrl});

  void setToken(String? token) {
    _token = token;
  }

  String? get token => _token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<Map<String, dynamic>> _handleResponse(http.Response response) async {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) {
        return {};
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    String message;
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      // Prefer detailed 'message' field, fall back to 'error' code
      final errorMessage = body['message'] as String?;
      final errorCode = body['error'] as String?;
      if (errorMessage != null && errorMessage.isNotEmpty) {
        message = errorMessage;
      } else if (errorCode != null) {
        message = errorCode;
      } else {
        message = 'Unknown error';
      }
    } catch (_) {
      message = response.body.isNotEmpty ? response.body : 'Unknown error';
    }

    throw ApiException(response.statusCode, message);
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? queryParams,
  }) async {
    var uri = Uri.parse('$baseUrl$path');
    if (queryParams != null && queryParams.isNotEmpty) {
      uri = uri.replace(queryParameters: queryParams);
    }
    print('[DEBUG] ApiClient.get - uri: $uri');
    final response = await http.get(uri, headers: _headers);
    print('[DEBUG] ApiClient.get - response: ${response.body}');
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) async {
    final encodedBody = body != null ? jsonEncode(body) : null;
    print('[DEBUG] ApiClient.post - path: $path');
    print('[DEBUG] ApiClient.post - body: $encodedBody');
    final response = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
      body: encodedBody,
    );
    print('[DEBUG] ApiClient.post - response: ${response.body}');
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> put(String path, [Map<String, dynamic>? body]) async {
    final encodedBody = body != null ? jsonEncode(body) : null;
    print('[DEBUG] ApiClient.put - path: $path');
    print('[DEBUG] ApiClient.put - body: $encodedBody');
    final response = await http.put(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
      body: encodedBody,
    );
    print('[DEBUG] ApiClient.put - response: ${response.body}');
    return _handleResponse(response);
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final response = await http.delete(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
    );
    return _handleResponse(response);
  }

  // Auth endpoints
  Future<Map<String, dynamic>> loginTenant(String tenantId, String password) async {
    return post('/api/auth/login', {
      'tenant_id': tenantId,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> loginSuperAdminWithYaimbo(String email, String password) async {
    return post('/api/auth/login', {
      'email': email,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> loginUser(String tenantId, String username, String password) async {
    return post('/api/auth/login', {
      'tenant_id': tenantId,
      'username': username,
      'password': password,
    });
  }

  Future<void> logout() async {
    await post('/api/auth/logout');
    _token = null;
  }

  Future<Map<String, dynamic>> getSession() async {
    return get('/api/auth/session');
  }

  // Admin profile (super admin only)
  Future<Map<String, dynamic>> getAdminProfile() async {
    return get('/api/admin/profile');
  }

  Future<Map<String, dynamic>> updateAdminProfile({String? email}) async {
    return put('/api/admin/profile', {
      if (email != null) 'email': email,
    });
  }

  Future<Map<String, dynamic>> updateAdminPassword(String currentPassword, String newPassword) async {
    return put('/api/admin/password', {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  // Status
  Future<Map<String, dynamic>> getStatus() async {
    return get('/api/status');
  }

  // Setup (first-run initialization)
  Future<Map<String, dynamic>> getSetupStatus() async {
    return get('/api/setup/status');
  }

  Future<Map<String, dynamic>> setSetupPassword(String password, String confirmPassword, {String? email}) async {
    return post('/api/setup/password', {
      'password': password,
      'confirm_password': confirmPassword,
      if (email != null && email.isNotEmpty) 'email': email,
    });
  }

  Future<Map<String, dynamic>> createSetupTenant(String password) async {
    return post('/api/setup/tenant', {
      'password': password,
    });
  }

  Future<Map<String, dynamic>> completeSetup() async {
    return post('/api/setup/complete');
  }

  // Yaimbo Auth (Setup - account linking)
  Future<Map<String, dynamic>> yaimboLogin(String email, String password) async {
    return post('/api/setup/login', {
      'email': email,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> yaimboRegister(String email, String password) async {
    return post('/api/setup/register', {
      'email': email,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> checkYaimboVerification(String email) async {
    return post('/api/setup/check-verification', {'email': email});
  }

  Future<Map<String, dynamic>> resendYaimboVerification(String email) async {
    return post('/api/setup/resend-verification', {'email': email});
  }

  // Setup TLS methods (no auth required during setup)
  Future<Map<String, dynamic>> getSetupServerIp() async {
    return get('/api/setup/server-ip');
  }

  Future<Map<String, dynamic>> checkSetupDns(String domain) async {
    return post('/api/setup/dns-check', {'domain': domain});
  }

  Future<Map<String, dynamic>> requestSetupTls({
    required String domain,
    required String email,
    bool staging = true,
  }) async {
    return post('/api/setup/tls', {
      'domain': domain,
      'email': email,
      'staging': staging,
    });
  }

  Future<Map<String, dynamic>> getSetupTlsStatus(String domain) async {
    return get('/api/setup/tls/status', queryParams: {'domain': domain});
  }

  // Tenants
  Future<Map<String, dynamic>> listTenants() async {
    return get('/api/tenants');
  }

  Future<Map<String, dynamic>> getTenant(String id) async {
    return get('/api/tenants/$id');
  }

  Future<Map<String, dynamic>> createTenant(Map<String, dynamic> data) async {
    return post('/api/tenants', data);
  }

  Future<Map<String, dynamic>> updateTenant(String id, Map<String, dynamic> data) async {
    return put('/api/tenants/$id', data);
  }

  Future<Map<String, dynamic>> deleteTenant(String id) async {
    return delete('/api/tenants/$id');
  }

  Future<Map<String, dynamic>> updateTenantPassword(String id, String password) async {
    return put('/api/tenants/$id/password', {'password': password});
  }

  Future<Map<String, dynamic>> getTenantProfile(String id) async {
    return get('/api/tenants/$id/profile');
  }

  Future<Map<String, dynamic>> updateTenantProfile(String id, {String? email}) async {
    return put('/api/tenants/$id/profile', {
      if (email != null) 'email': email,
    });
  }

  Future<Map<String, dynamic>> changeTenantPassword(String id, String currentPassword, String newPassword) async {
    return put('/api/tenants/$id/password/change', {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  // Domains
  Future<Map<String, dynamic>> listDomains() async {
    return get('/api/domains');
  }

  Future<Map<String, dynamic>> getDomain(String domain) async {
    return get('/api/domains/$domain');
  }

  Future<Map<String, dynamic>> createDomain(String domain, {String? tenantId}) async {
    return post('/api/domains', {
      'domain': domain,
      if (tenantId != null) 'tenant_id': tenantId,
    });
  }

  Future<Map<String, dynamic>> deleteDomain(String domain) async {
    return delete('/api/domains/$domain');
  }

  Future<Map<String, dynamic>> initiateVerification(String domain) async {
    return post('/api/domains/$domain/verify');
  }

  Future<Map<String, dynamic>> checkVerification(String domain) async {
    return get('/api/domains/$domain/verify/status');
  }

  Future<Map<String, dynamic>> transferDomain(String domain, String newTenantId) async {
    return post('/api/domains/$domain/transfer', {'tenant_id': newTenantId});
  }

  // Routes
  Future<Map<String, dynamic>> listRoutes(String tenantId) async {
    return get('/api/tenants/$tenantId/routes');
  }

  Future<Map<String, dynamic>> createRoute(String tenantId, Map<String, dynamic> data) async {
    return post('/api/tenants/$tenantId/routes', data);
  }

  Future<Map<String, dynamic>> updateRoute(String tenantId, String routeId, Map<String, dynamic> data) async {
    return put('/api/tenants/$tenantId/routes/$routeId', data);
  }

  Future<Map<String, dynamic>> deleteRoute(String tenantId, String routeId) async {
    return delete('/api/tenants/$tenantId/routes/$routeId');
  }

  Future<Map<String, dynamic>> getRoute(String tenantId, String routeId) async {
    return get('/api/tenants/$tenantId/routes/$routeId');
  }

  Future<Map<String, dynamic>> reorderRoutes(String tenantId, List<String> order) async {
    return post('/api/tenants/$tenantId/routes/reorder', {'order': order});
  }

  Future<Map<String, dynamic>> getRoutesHealth(String tenantId) async {
    return get('/api/tenants/$tenantId/routes/health');
  }

  Future<Map<String, dynamic>> getRouteHealth(String tenantId, String routeId) async {
    return get('/api/tenants/$tenantId/routes/$routeId/health');
  }

  // Global Config Defaults (Super-Admin)
  Future<Map<String, dynamic>> getGlobalConfigDefaults() async {
    return get('/api/config/defaults');
  }

  Future<Map<String, dynamic>> updateGlobalConfigDefaults(Map<String, dynamic> defaults) async {
    return put('/api/config/defaults', defaults);
  }

  // Global DoS Defaults (Super-Admin)
  Future<Map<String, dynamic>> getGlobalDosDefaults() async {
    return get('/api/config/dos-defaults');
  }

  Future<Map<String, dynamic>> updateGlobalDosDefaults(Map<String, dynamic> defaults) async {
    return put('/api/config/dos-defaults', defaults);
  }

  // Quota Presets (Super-Admin)
  Future<Map<String, dynamic>> getQuotaPresets() async {
    return get('/api/config/quota-presets');
  }

  Future<Map<String, dynamic>> updateQuotaPresets(Map<String, dynamic> presets) async {
    return put('/api/config/quota-presets', presets);
  }

  // Billing (Super-Admin + Agency Tier)
  Future<Map<String, dynamic>> getBillingConfig() async {
    return get('/api/billing/config');
  }

  Future<Map<String, dynamic>> updateBillingConfig(Map<String, dynamic> config) async {
    return put('/api/billing/config', config);
  }

  Future<Map<String, dynamic>> getInvoiceConfig() async {
    return get('/api/billing/invoice-config');
  }

  Future<Map<String, dynamic>> updateInvoiceConfig(Map<String, dynamic> config) async {
    return put('/api/billing/invoice-config', config);
  }

  Future<Map<String, dynamic>> getBillingPresets() async {
    return get('/api/billing/presets');
  }

  Future<Map<String, dynamic>> updateBillingPresets(Map<String, int> prices) async {
    return put('/api/billing/presets', prices);
  }

  Future<Map<String, dynamic>> getBillingTenants() async {
    return get('/api/billing/tenants');
  }

  Future<Map<String, dynamic>> getBillingTenant(String tenantId) async {
    return get('/api/billing/tenants/$tenantId');
  }

  Future<Map<String, dynamic>> calculateBilling() async {
    return post('/api/billing/calculate');
  }

  Future<String> exportBilling({String format = 'csv', String period = 'current'}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/billing/export?format=$format&period=$period'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, response.body);
    }
    return response.body;
  }

  Future<Map<String, dynamic>> exportBillingJson({String format = 'json', String period = 'current'}) async {
    return get('/api/billing/export?format=$format&period=$period');
  }

  Future<Map<String, dynamic>> getBillingHistory() async {
    return get('/api/billing/history');
  }

  Future<Map<String, dynamic>> archiveBillingMonth() async {
    return post('/api/billing/archive');
  }

  Future<Map<String, dynamic>> getArchivedBillingMonth(String period) async {
    return get('/api/billing/history/$period');
  }

  /// Get usage trends for a tenant (accessible by tenant and super-admin)
  Future<Map<String, dynamic>> getUsageTrends(String tenantId, {int months = 3}) async {
    return get('/api/billing/trends/$tenantId', queryParams: {'months': months.toString()});
  }

  /// Send invoice email to a specific tenant
  Future<Map<String, dynamic>> sendInvoice(String tenantId, {String period = 'current'}) async {
    return post('/api/billing/tenants/$tenantId/send-invoice?period=$period', {});
  }

  /// Send invoices to all tenants with contact emails
  Future<Map<String, dynamic>> sendAllInvoices({String period = 'current'}) async {
    return post('/api/billing/send-all-invoices?period=$period', {});
  }

  // GeoIP Database (Super-Admin, Global Settings)
  Future<Map<String, dynamic>> getGeoIpSettings() async {
    return get('/api/geoip/settings');
  }

  Future<Map<String, dynamic>> updateGeoIpSettings(Map<String, dynamic> settings) async {
    return put('/api/geoip/settings', settings);
  }

  Future<Map<String, dynamic>> getGeoIpStatus() async {
    return get('/api/geoip/status');
  }

  Future<Map<String, dynamic>> getGeoIpProgress() async {
    return get('/api/geoip/progress');
  }

  Future<Map<String, dynamic>> downloadGeoIpDatabases() async {
    return post('/api/geoip/download');
  }

  Future<Map<String, dynamic>> loadGeoIpDatabases() async {
    return post('/api/geoip/load');
  }

  Future<Map<String, dynamic>> lookupGeoIp(String ip) async {
    final encodedIp = Uri.encodeComponent(ip);
    return get('/api/geoip/lookup/$encodedIp');
  }

  // Config (per-tenant)
  Future<Map<String, dynamic>> getConfig(String tenantId) async {
    return get('/api/tenants/$tenantId/config');
  }

  Future<Map<String, dynamic>> updateConfig(String tenantId, Map<String, dynamic> config) async {
    return put('/api/tenants/$tenantId/config', config);
  }

  // Quota (per-tenant)
  Future<Map<String, dynamic>> getQuota(String tenantId) async {
    return get('/api/tenants/$tenantId/quota');
  }

  Future<Map<String, dynamic>> updateQuota(String tenantId, Map<String, dynamic> quota) async {
    return put('/api/tenants/$tenantId/quota', quota);
  }

  Future<Map<String, dynamic>> updateQuotaSelfService(String tenantId, String preset) async {
    return put('/api/tenants/$tenantId/quota/self-service', {'preset': preset});
  }

  // API Keys
  Future<Map<String, dynamic>> listApiKeys(String tenantId) async {
    return get('/api/tenants/$tenantId/apikeys');
  }

  Future<Map<String, dynamic>> createApiKey(String tenantId, {String? name}) async {
    return post('/api/tenants/$tenantId/apikeys', {
      if (name != null) 'name': name,
    });
  }

  Future<Map<String, dynamic>> deleteApiKey(String tenantId, String keyId) async {
    return delete('/api/tenants/$tenantId/apikeys/$keyId');
  }

  // Admin API Keys (Super-Admin Only)
  Future<Map<String, dynamic>> listAdminApiKeys() async {
    return get('/api/admin/apikeys');
  }

  Future<Map<String, dynamic>> createAdminApiKey({String? name}) async {
    return post('/api/admin/apikeys', {
      if (name != null) 'name': name,
    });
  }

  Future<Map<String, dynamic>> deleteAdminApiKey(String keyId) async {
    return delete('/api/admin/apikeys/$keyId');
  }

  // Metrics
  Future<Map<String, dynamic>> getMetricsSummary(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/summary');
  }

  Future<Map<String, dynamic>> getMetricsTimeSeries(String tenantId, {String metric = 'requests', String period = '1h'}) async {
    return get('/api/tenants/$tenantId/metrics/timeseries', queryParams: {'metric': metric, 'period': period});
  }

  Future<Map<String, dynamic>> getRouteMetrics(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/routes');
  }

  Future<Map<String, dynamic>> getRecentErrors(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/errors');
  }

  Future<Map<String, dynamic>> getConnections(String tenantId, {int limit = 50, int offset = 0, String sortBy = 'recent'}) async {
    return get('/api/tenants/$tenantId/metrics/connections', queryParams: {
      'limit': limit.toString(),
      'offset': offset.toString(),
      'sort': sortBy,
    });
  }

  Future<Map<String, dynamic>> getBotMetricsSummary(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/bot-summary');
  }

  Future<Map<String, dynamic>> getWafMetricsSummary(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/crs-summary');
  }

  // Auto-block configuration
  Future<Map<String, dynamic>> getAutoBlockConfig(String tenantId) async {
    return get('/api/tenants/$tenantId/bot-protection/auto-block');
  }

  Future<Map<String, dynamic>> updateAutoBlockConfig(
    String tenantId, {
    required String mode,  // 'off', 'warn', or 'block'
    required int threshold,
    required int durationHours,
    required String resetMode,
  }) async {
    return put('/api/tenants/$tenantId/bot-protection/auto-block', {
      'mode': mode,
      'threshold': threshold,
      'duration_hours': durationHours,
      'reset_mode': resetMode,
    });
  }

  Future<Map<String, dynamic>> resetAutoBlockCounts(String tenantId) async {
    return post('/api/tenants/$tenantId/bot-protection/auto-block/reset-counts', null);
  }

  // Bot Protection Whitelist
  Future<Map<String, dynamic>> getBotProtection(String tenantId) async {
    return get('/api/tenants/$tenantId/bot-protection');
  }

  Future<Map<String, dynamic>> addWhitelistEntry(String tenantId, String entry) async {
    return post('/api/tenants/$tenantId/bot-protection/whitelist', {'entry': entry});
  }

  Future<Map<String, dynamic>> removeWhitelistEntry(String tenantId, String entry) async {
    final encodedEntry = Uri.encodeComponent(entry);
    return delete('/api/tenants/$tenantId/bot-protection/whitelist/$encodedEntry');
  }

  // Global Whitelist (bypasses ALL blocking)
  Future<Map<String, dynamic>> getGlobalWhitelist(String tenantId) async {
    return get('/api/tenants/$tenantId/whitelist');
  }

  Future<Map<String, dynamic>> addGlobalWhitelistEntry(
    String tenantId, {
    required String type, // 'ip' or 'cidr'
    required String value,
    String? note,
  }) async {
    return post('/api/tenants/$tenantId/whitelist', {
      'type': type,
      'value': value,
      if (note != null) 'note': note,
    });
  }

  Future<Map<String, dynamic>> removeGlobalWhitelistEntry(String tenantId, String entry) async {
    final encodedEntry = Uri.encodeComponent(entry);
    return delete('/api/tenants/$tenantId/whitelist/$encodedEntry');
  }

  Future<Map<String, dynamic>> updateGlobalWhitelistEntry(
    String tenantId,
    String entry, {
    String? note,
  }) async {
    final encodedEntry = Uri.encodeComponent(entry);
    return put('/api/tenants/$tenantId/whitelist/$encodedEntry', {
      if (note != null) 'note': note,
    });
  }

  // IP Blocking
  Future<Map<String, dynamic>> getBlockedIps(String tenantId) async {
    return get('/api/tenants/$tenantId/connections/blocked');
  }

  Future<Map<String, dynamic>> blockIp(String tenantId, String ip, {String? reason}) async {
    // URL-encode IP to handle IPv6 addresses with colons
    final encodedIp = Uri.encodeComponent(ip);
    return post('/api/tenants/$tenantId/connections/$encodedIp/block', reason != null ? {'reason': reason} : null);
  }

  Future<Map<String, dynamic>> unblockIp(String tenantId, String ip) async {
    // URL-encode IP to handle IPv6 addresses with colons
    final encodedIp = Uri.encodeComponent(ip);
    return delete('/api/tenants/$tenantId/connections/$encodedIp/block');
  }

  // Permanent IP Blocking
  Future<Map<String, dynamic>> getPermanentBlocks(String tenantId) async {
    return get('/api/tenants/$tenantId/blocks/permanent');
  }

  Future<Map<String, dynamic>> addPermanentBlock(String tenantId, String ip, {String? reason}) async {
    return post('/api/tenants/$tenantId/blocks/permanent', {
      'ip': ip,
      if (reason != null) 'reason': reason,
    });
  }

  Future<Map<String, dynamic>> removePermanentBlock(String tenantId, String ip) async {
    // URL-encode IP to handle IPv6 addresses with colons
    final encodedIp = Uri.encodeComponent(ip);
    return delete('/api/tenants/$tenantId/blocks/permanent/$encodedIp');
  }

  Future<Map<String, dynamic>> deleteMetrics(String tenantId) async {
    return delete('/api/tenants/$tenantId/metrics');
  }

  // Global Metrics (Super-Admin)
  Future<Map<String, dynamic>> getGlobalMetrics() async {
    return get('/api/metrics/global');
  }

  // Proxy Instances (Super-Admin)
  Future<Map<String, dynamic>> getInstances() async {
    return get('/api/metrics/instances');
  }

  // Audit Log
  Future<Map<String, dynamic>> getAuditLog(String tenantId) async {
    return get('/api/tenants/$tenantId/audit');
  }

  // Operational Users
  Future<Map<String, dynamic>> listUsers(String tenantId) async {
    return get('/api/tenants/$tenantId/users');
  }

  Future<Map<String, dynamic>> createUser(String tenantId, {
    required String username,
    required String password,
    required String role,
  }) async {
    return post('/api/tenants/$tenantId/users', {
      'username': username,
      'password': password,
      'role': role,
    });
  }

  Future<Map<String, dynamic>> getUser(String tenantId, String userId) async {
    return get('/api/tenants/$tenantId/users/$userId');
  }

  Future<Map<String, dynamic>> updateUser(String tenantId, String userId, Map<String, dynamic> data) async {
    return put('/api/tenants/$tenantId/users/$userId', data);
  }

  Future<Map<String, dynamic>> deleteUser(String tenantId, String userId) async {
    return delete('/api/tenants/$tenantId/users/$userId');
  }

  Future<Map<String, dynamic>> updateUserPassword(String tenantId, String userId, String password) async {
    return put('/api/tenants/$tenantId/users/$userId/password', {'password': password});
  }

  Future<Map<String, dynamic>> updateUserEnabled(String tenantId, String userId, bool enabled) async {
    return put('/api/tenants/$tenantId/users/$userId/enabled', {'enabled': enabled});
  }

  // TLS Management
  Future<Map<String, dynamic>> getTlsConfig(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return get('/api/domains/$encodedDomain/tls');
  }

  Future<Map<String, dynamic>> updateTlsConfig(String domain, Map<String, dynamic> config) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return put('/api/domains/$encodedDomain/tls', config);
  }

  Future<Map<String, dynamic>> removeTlsConfig(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return delete('/api/domains/$encodedDomain/tls');
  }

  Future<Map<String, dynamic>> uploadTlsCertificate(
    String domain, {
    required String certPem,
    required String keyPem,
    String? chainPem,
  }) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return post('/api/domains/$encodedDomain/tls/upload', {
      'cert': certPem,
      'key': keyPem,
      if (chainPem != null) 'chain': chainPem,
    });
  }

  Future<Map<String, dynamic>> requestAcmeCertificate(
    String domain, {
    required String email,
    bool staging = true,
  }) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return post('/api/domains/$encodedDomain/tls/acme', {
      'email': email,
      'staging': staging,
    });
  }

  Future<Map<String, dynamic>> getTlsStatus(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return get('/api/domains/$encodedDomain/tls/status');
  }

  Future<Map<String, dynamic>> getTlsSummary() async {
    return get('/api/tls/summary');
  }

  Future<Map<String, dynamic>> renewTlsCertificate(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return post('/api/domains/$encodedDomain/tls/renew');
  }

  // DNS verification methods
  Future<Map<String, dynamic>> checkDns(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return get('/api/domains/$encodedDomain/dns/check');
  }

  Future<Map<String, dynamic>> getDnsInstructions(String domain) async {
    final encodedDomain = Uri.encodeComponent(domain);
    return get('/api/domains/$encodedDomain/dns/instructions');
  }

  Future<Map<String, dynamic>> getServerIp() async {
    return get('/api/dns/server-ip');
  }

  // ============================================================
  // Bot Signatures (Global)
  // ============================================================

  Future<Map<String, dynamic>> getBotSignatures() async {
    return get('/api/bot-signatures');
  }

  Future<Map<String, dynamic>> updateBotProtectionCategory(String tenantId, String categoryId, bool enabled) async {
    return put('/api/tenants/$tenantId/bot-protection/categories/$categoryId', {'enabled': enabled});
  }

  Future<Map<String, dynamic>> getRecentBotBlocks(String tenantId) async {
    return get('/api/tenants/$tenantId/bot-protection/recent-blocks');
  }

  // ============================================================
  // OWASP CRS / WAF (Global - Super-Admin)
  // ============================================================

  Future<Map<String, dynamic>> getCrsReleases() async {
    return get('/api/crs/releases');
  }

  Future<Map<String, dynamic>> getCrsSettings() async {
    return get('/api/crs/settings');
  }

  Future<Map<String, dynamic>> getCrsStatus() async {
    return get('/api/crs/status');
  }

  Future<Map<String, dynamic>> getCrsProgress() async {
    return get('/api/crs/progress');
  }

  Future<Map<String, dynamic>> downloadCrs({String? version}) async {
    return post('/api/crs/download', version != null ? {'version': version} : null);
  }

  Future<Map<String, dynamic>> loadCrs() async {
    return post('/api/crs/load');
  }

  Future<Map<String, dynamic>> getCrsPresets() async {
    return get('/api/crs/presets');
  }

  Future<Map<String, dynamic>> getCrsPerformanceStats() async {
    return get('/api/crs/performance-stats');
  }

  Future<Map<String, dynamic>> getCrsBackup() async {
    return get('/api/crs/backup');
  }

  Future<Map<String, dynamic>> restoreCrs(Map<String, dynamic> backup) async {
    return post('/api/crs/restore', backup);
  }

  // ============================================================
  // OWASP CRS / WAF (Per-Tenant)
  // ============================================================

  Future<Map<String, dynamic>> getCrsConfig(String tenantId) async {
    return get('/api/tenants/$tenantId/crs');
  }

  Future<Map<String, dynamic>> updateCrsConfig(String tenantId, Map<String, dynamic> config) async {
    return put('/api/tenants/$tenantId/crs', config);
  }

  Future<Map<String, dynamic>> updateCrsCategory(String tenantId, String categoryId, bool enabled) async {
    return put('/api/tenants/$tenantId/crs/categories/$categoryId', {'enabled': enabled});
  }

  Future<Map<String, dynamic>> getCrsCategoryRules(String tenantId, String categoryId) async {
    return get('/api/tenants/$tenantId/crs/categories/$categoryId/rules');
  }

  Future<Map<String, dynamic>> updateCrsCategoryRules(String tenantId, String categoryId, Map<String, dynamic> rules) async {
    return put('/api/tenants/$tenantId/crs/categories/$categoryId/rules', rules);
  }

  Future<Map<String, dynamic>> resetCrsCategory(String tenantId, String categoryId) async {
    return post('/api/tenants/$tenantId/crs/categories/$categoryId/reset');
  }

  Future<Map<String, dynamic>> addCrsExclusion(String tenantId, String ruleId) async {
    return post('/api/tenants/$tenantId/crs/exclusions', {'rule_id': ruleId});
  }

  Future<Map<String, dynamic>> removeCrsExclusion(String tenantId, String ruleId) async {
    return delete('/api/tenants/$tenantId/crs/exclusions/$ruleId');
  }

  Future<Map<String, dynamic>> addCrsInclusion(String tenantId, String ruleId) async {
    return post('/api/tenants/$tenantId/crs/inclusions', {'rule_id': ruleId});
  }

  Future<Map<String, dynamic>> removeCrsInclusion(String tenantId, String ruleId) async {
    return delete('/api/tenants/$tenantId/crs/inclusions/$ruleId');
  }

  Future<Map<String, dynamic>> addCrsWhitelist(String tenantId, String path) async {
    return post('/api/tenants/$tenantId/crs/whitelist', {'path': path});
  }

  Future<Map<String, dynamic>> removeCrsWhitelist(String tenantId, String path) async {
    final encodedPath = Uri.encodeComponent(path);
    return delete('/api/tenants/$tenantId/crs/whitelist/$encodedPath');
  }

  Future<Map<String, dynamic>> getRecentCrsBlocks(String tenantId) async {
    return get('/api/tenants/$tenantId/crs/recent-blocks');
  }

  Future<Map<String, dynamic>> applyCrsPreset(String tenantId, String presetId) async {
    return post('/api/tenants/$tenantId/crs/preset', {'preset_id': presetId});
  }

  Future<Map<String, dynamic>> clearCrsPreset(String tenantId) async {
    return delete('/api/tenants/$tenantId/crs/preset');
  }

  Future<Map<String, dynamic>> testCrsRules(String tenantId, Map<String, dynamic> request) async {
    return post('/api/tenants/$tenantId/crs/test', request);
  }

  Future<Map<String, dynamic>> getCrsAutoBlock(String tenantId) async {
    return get('/api/tenants/$tenantId/crs/auto-block');
  }

  Future<Map<String, dynamic>> updateCrsAutoBlock(String tenantId, Map<String, dynamic> config) async {
    return put('/api/tenants/$tenantId/crs/auto-block', config);
  }

  Future<Map<String, dynamic>> resetCrsAutoBlockCounts(String tenantId) async {
    return post('/api/tenants/$tenantId/crs/auto-block/reset');
  }

  // ============================================================
  // DoS Protection (Per-Tenant)
  // ============================================================

  Future<Map<String, dynamic>> getDosConfig(String tenantId) async {
    return get('/api/tenants/$tenantId/dos');
  }

  Future<Map<String, dynamic>> updateDosConfig(String tenantId, Map<String, dynamic> config) async {
    return put('/api/tenants/$tenantId/dos', config);
  }

  Future<Map<String, dynamic>> getDosStatus(String tenantId) async {
    return get('/api/tenants/$tenantId/dos/status');
  }

  Future<Map<String, dynamic>> getDosAttacks(String tenantId) async {
    return get('/api/tenants/$tenantId/dos/attacks');
  }

  Future<Map<String, dynamic>> getDosBlocks(String tenantId) async {
    return get('/api/tenants/$tenantId/dos/blocks');
  }

  Future<Map<String, dynamic>> addDosBlock(String tenantId, String ip, {String? reason, int? durationSecs}) async {
    return post('/api/tenants/$tenantId/dos/blocks', {
      'ip': ip,
      if (reason != null) 'reason': reason,
      if (durationSecs != null) 'duration_secs': durationSecs,
    });
  }

  Future<Map<String, dynamic>> removeDosBlock(String tenantId, String ip) async {
    final encodedIp = Uri.encodeComponent(ip);
    return delete('/api/tenants/$tenantId/dos/blocks/$encodedIp');
  }

  Future<Map<String, dynamic>> resetDosCounters(String tenantId) async {
    return post('/api/tenants/$tenantId/dos/reset-counters');
  }

  Future<Map<String, dynamic>> getDosMetricsSummary(String tenantId) async {
    return get('/api/tenants/$tenantId/metrics/dos-summary');
  }

  // ============================================================
  // License Management (Super-Admin)
  // ============================================================

  /// Get license status and details
  Future<Map<String, dynamic>> getLicenseStatus() async {
    return get('/api/admin/license');
  }

  /// Upload/update license key
  Future<Map<String, dynamic>> uploadLicense(String licenseKey) async {
    return put('/api/admin/license', {'license_key': licenseKey});
  }

  /// Remove license (revert to unlicensed/free tier)
  Future<Map<String, dynamic>> removeLicense() async {
    return delete('/api/admin/license');
  }

  /// Get phone-home settings
  Future<Map<String, dynamic>> getPhoneHomeSettings() async {
    return get('/api/admin/phone-home');
  }

  /// Update phone-home settings
  Future<Map<String, dynamic>> updatePhoneHomeSettings({bool? enabled, String? url}) async {
    return put('/api/admin/phone-home', {
      if (enabled != null) 'enabled': enabled,
      if (url != null) 'url': url,
    });
  }

  /// Activate license by ID (auto-fetch from portal)
  Future<Map<String, dynamic>> activateLicense(String licenseId, {String? portalUrl, String? token}) async {
    return post('/api/admin/license/activate', {
      'license_id': licenseId,
      if (portalUrl != null) 'portal_url': portalUrl,
      if (token != null) 'token': token,
    });
  }

  /// Force refresh license from portal
  Future<Map<String, dynamic>> refreshLicense() async {
    return post('/api/admin/license/refresh');
  }

  /// Lookup licenses by email and password (authenticates with portal)
  Future<Map<String, dynamic>> lookupLicensesByEmail(String email, String password) async {
    return post('/api/admin/license/lookup', {'email': email, 'password': password});
  }

  /// Lookup licenses using stored portal credentials (linked account)
  Future<Map<String, dynamic>> lookupLinkedLicenses() async {
    return post('/api/admin/license/lookup-linked');
  }

  /// Get the stored portal email for UI pre-population
  Future<String?> getPortalEmail() async {
    final response = await get('/api/admin/license/portal-email');
    return response['email'] as String?;
  }

  // ============================================================
  // Instance Access List (Super-Admin)
  // ============================================================

  /// Get list of authorized users for this instance
  Future<Map<String, dynamic>> getAccessList() async {
    return get('/api/admin/access');
  }

  /// Add a user to the access list
  Future<Map<String, dynamic>> addAccessUser({
    required String customerId,
    required String email,
  }) async {
    return post('/api/admin/access', {
      'customer_id': customerId,
      'email': email,
    });
  }

  /// Remove a user from the access list
  Future<Map<String, dynamic>> removeAccessUser(String customerId) async {
    return delete('/api/admin/access/$customerId');
  }

  /// Lookup a portal user by email (to get customer_id before adding)
  Future<Map<String, dynamic>> lookupAccessUser(String email) async {
    final encodedEmail = Uri.encodeComponent(email);
    return get('/api/admin/access/lookup?email=$encodedEmail');
  }

  // ============================================================
  // Version Update Checking
  // ============================================================

  /// Check for available updates
  Future<Map<String, dynamic>> checkVersion() async {
    return get('/api/admin/version-check');
  }

  /// Dismiss the update banner for a specific version
  Future<Map<String, dynamic>> dismissUpdate(String version) async {
    return post('/api/admin/version-check/dismiss', {'version': version});
  }

  /// Get the dismissed version
  Future<Map<String, dynamic>> getDismissedVersion() async {
    return get('/api/admin/version-check/dismissed');
  }

  // ============================================================
  // AI Assistant (Professional+ Tier)
  // ============================================================

  /// Send a message to the AI assistant for analysis
  Future<Map<String, dynamic>> aiAssistantAnalyze(
    String tenantId, {
    required String message,
    required String mode,
    String? sessionId,
    List<Map<String, dynamic>>? history,
    String? model,
    Map<String, dynamic>? screenContext,
  }) async {
    return post('/api/tenants/$tenantId/ai-assistant/analyze', {
      'message': message,
      'mode': mode,
      if (sessionId != null) 'session_id': sessionId,
      if (history != null) 'history': history,
      if (model != null) 'model': model,
      if (screenContext != null) 'screen_context': screenContext,
    });
  }

  /// Apply approved AI actions
  Future<Map<String, dynamic>> aiAssistantApply(
    String tenantId, {
    required List<String> actionIds,
    String? sessionId,
  }) async {
    return post('/api/tenants/$tenantId/ai-assistant/apply', {
      'action_ids': actionIds,
      if (sessionId != null) 'session_id': sessionId,
    });
  }

  /// Get AI assistant action history
  Future<Map<String, dynamic>> aiAssistantGetHistory(
    String tenantId, {
    int limit = 50,
  }) async {
    return get('/api/tenants/$tenantId/ai-assistant/history', queryParams: {
      'limit': limit.toString(),
    });
  }

  /// Get AI assistant settings
  Future<Map<String, dynamic>> aiAssistantGetSettings(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/settings');
  }

  /// Update AI assistant settings
  Future<Map<String, dynamic>> aiAssistantUpdateSettings(
    String tenantId, {
    bool? enabled,
    String? mode,
  }) async {
    return put('/api/tenants/$tenantId/ai-assistant/settings', {
      if (enabled != null) 'enabled': enabled,
      if (mode != null) 'mode': mode,
    });
  }

  /// Clear AI assistant session
  Future<Map<String, dynamic>> aiAssistantClearSession(
    String tenantId,
    String sessionId,
  ) async {
    return delete('/api/tenants/$tenantId/ai-assistant/session?session_id=$sessionId');
  }

  /// Get current WAF context (for debugging)
  Future<Map<String, dynamic>> aiAssistantGetContext(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/context');
  }

  /// List all AI assistant sessions for a tenant
  Future<Map<String, dynamic>> aiAssistantListSessions(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/sessions');
  }

  /// Get a specific AI assistant session
  Future<Map<String, dynamic>> aiAssistantGetSession(
    String tenantId,
    String sessionId,
  ) async {
    return get('/api/tenants/$tenantId/ai-assistant/sessions/$sessionId');
  }

  /// Update pending actions for a session (used when rejecting actions)
  Future<void> aiAssistantUpdateSessionActions(
    String tenantId,
    String sessionId,
    List<Map<String, dynamic>> pendingActions,
  ) async {
    await put(
      '/api/tenants/$tenantId/ai-assistant/sessions/$sessionId/actions',
      {'pending_actions': pendingActions},
    );
  }

  /// Get AI assistant status (super-admin)
  Future<Map<String, dynamic>> aiAssistantGetStatus() async {
    return get('/api/ai-assistant/status');
  }

  /// Get AI admin settings (super-admin only)
  Future<Map<String, dynamic>> getAiAdminSettings() async {
    return get('/api/admin/ai/settings');
  }

  /// Update AI admin settings (super-admin only)
  Future<Map<String, dynamic>> updateAiAdminSettings({String? apiKey}) async {
    return put('/api/admin/ai/settings', {
      if (apiKey != null) 'api_key': apiKey,
    });
  }

  // ============================================
  // AI Assistant Alerts
  // ============================================

  /// Get full alert state (config, recipients, rules, history)
  Future<Map<String, dynamic>> getAiAlerts(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/alerts');
  }

  /// Update alert configuration
  Future<Map<String, dynamic>> updateAiAlertConfig(
    String tenantId, {
    required bool enabled,
    required bool includeSuperAdmin,
    required String minSeverity,
    required int cooldownHours,
    required String digestMode,
  }) async {
    return put('/api/tenants/$tenantId/ai-assistant/alerts/config', {
      'enabled': enabled,
      'include_super_admin': includeSuperAdmin,
      'min_severity': minSeverity,
      'cooldown_hours': cooldownHours,
      'digest_mode': digestMode,
    });
  }

  /// Get alert rules
  Future<Map<String, dynamic>> getAiAlertRules(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/alerts/rules');
  }

  /// Create an alert rule
  Future<Map<String, dynamic>> createAiAlertRule(
    String tenantId,
    Map<String, dynamic> rule,
  ) async {
    return post('/api/tenants/$tenantId/ai-assistant/alerts/rules', rule);
  }

  /// Update an alert rule
  Future<Map<String, dynamic>> updateAiAlertRule(
    String tenantId,
    String ruleId,
    Map<String, dynamic> rule,
  ) async {
    return put('/api/tenants/$tenantId/ai-assistant/alerts/rules/$ruleId', rule);
  }

  /// Delete an alert rule
  Future<Map<String, dynamic>> deleteAiAlertRule(
    String tenantId,
    String ruleId,
  ) async {
    return delete('/api/tenants/$tenantId/ai-assistant/alerts/rules/$ruleId');
  }

  /// Toggle an alert rule's enabled state
  Future<Map<String, dynamic>> toggleAiAlertRule(
    String tenantId,
    String ruleId,
  ) async {
    return post('/api/tenants/$tenantId/ai-assistant/alerts/rules/$ruleId/toggle', {});
  }

  /// Send a test alert
  Future<Map<String, dynamic>> sendTestAiAlert(String tenantId) async {
    return post('/api/tenants/$tenantId/ai-assistant/alerts/test', {});
  }

  /// Get alert history
  Future<Map<String, dynamic>> getAiAlertHistory(
    String tenantId, {
    int limit = 100,
    int offset = 0,
  }) async {
    return get('/api/tenants/$tenantId/ai-assistant/alerts/history', queryParams: {
      'limit': limit.toString(),
      'offset': offset.toString(),
    });
  }

  /// Get alert recipients
  Future<Map<String, dynamic>> getAiAlertRecipients(String tenantId) async {
    return get('/api/tenants/$tenantId/ai-assistant/alerts/recipients');
  }

  /// Update alert recipients
  Future<Map<String, dynamic>> updateAiAlertRecipients(
    String tenantId,
    List<String> recipients,
  ) async {
    return put('/api/tenants/$tenantId/ai-assistant/alerts/recipients', {
      'recipients': recipients,
    });
  }

  /// Seed default alert rules (super-admin only)
  Future<Map<String, dynamic>> seedAiAlertDefaults(String tenantId) async {
    return post('/api/tenants/$tenantId/ai-assistant/alerts/seed-defaults', {});
  }
}
