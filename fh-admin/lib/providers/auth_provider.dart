import 'dart:html' as html;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'license_provider.dart';

// Auth state
class AuthState {
  final bool isAuthenticated;
  final bool isLoading;
  final String? tenantId;
  final bool isSuperAdmin;
  final String? role; // 'admin' or 'operator'
  final String? userId; // null for tenant-admin, set for operational users
  final String? username; // Display name for operational users
  final String? error;

  const AuthState({
    this.isAuthenticated = false,
    this.isLoading = false,
    this.tenantId,
    this.isSuperAdmin = false,
    this.role,
    this.userId,
    this.username,
    this.error,
  });

  /// Check if current user is an operator (read-only + IP blocking)
  bool get isOperator => role == 'operator';

  /// Check if current user has write access
  bool get hasWriteAccess => isSuperAdmin || role == 'admin';

  /// Check if current user is logged in as an operational user (not tenant-admin)
  bool get isOperationalUser => userId != null;

  AuthState copyWith({
    bool? isAuthenticated,
    bool? isLoading,
    String? tenantId,
    bool? isSuperAdmin,
    String? role,
    String? userId,
    String? username,
    String? error,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isLoading: isLoading ?? this.isLoading,
      tenantId: tenantId ?? this.tenantId,
      isSuperAdmin: isSuperAdmin ?? this.isSuperAdmin,
      role: role ?? this.role,
      userId: userId ?? this.userId,
      username: username ?? this.username,
      error: error,
    );
  }
}

// API client provider
final apiClientProvider = Provider<ApiClient>((ref) {
  // In production, backend serves Flutter web, so same origin works
  // In development, Flutter runs on port 3000, backend on port 8888
  final origin = html.window.location.origin;
  final pathname = html.window.location.pathname ?? '';

  // If served from /_admin/, include that in the base URL
  // This handles the fh-client proxy case
  String basePath = '';
  if (pathname.startsWith('/_admin')) {
    basePath = '/_admin';
  }

  final baseUrl = origin.contains(':3000')
      ? '${origin.replaceFirst(':3000', ':8888')}$basePath'
      : '$origin$basePath';
  return ApiClient(baseUrl: baseUrl);
});

// Auth notifier
class AuthNotifier extends StateNotifier<AuthState> {
  final ApiClient apiClient;
  final Ref _ref;

  AuthNotifier(this.apiClient, this._ref) : super(const AuthState()) {
    _restoreSession();
  }

  /// Load license status after successful authentication
  /// For super-admin, loads full license details from /api/admin/license
  /// For tenants, uses the tier from the session response
  void _loadLicenseStatus({bool isSuperAdmin = false, String? sessionTier}) {
    if (isSuperAdmin) {
      // Super-admin can access full license endpoint
      _ref.read(licenseProvider.notifier).loadLicenseStatus();
    } else {
      // For tenants, set the tier from session response (default to 'free' if not provided)
      _ref.read(licenseProvider.notifier).setTierFromSession(sessionTier ?? 'free');
    }
  }

  Future<void> _restoreSession() async {
    final token = html.window.localStorage['fh_admin_token'];
    if (token != null && token.isNotEmpty) {
      state = state.copyWith(isLoading: true);
      apiClient.setToken(token);

      try {
        final session = await apiClient.getSession();
        final isSuperAdmin = session['is_super_admin'] as bool? ?? false;

        // Extract tier from session's license info
        final license = session['license'] as Map<String, dynamic>?;
        final sessionTier = license?['tier'] as String?;

        state = AuthState(
          isAuthenticated: true,
          tenantId: session['tenant_id'] as String?,
          isSuperAdmin: isSuperAdmin,
          role: session['role'] as String?,
          userId: session['user_id'] as String?,
          username: session['username'] as String?,
        );
        // Load license status after successful session restore
        _loadLicenseStatus(isSuperAdmin: isSuperAdmin, sessionTier: sessionTier);
      } catch (e) {
        // Token invalid, clear it
        html.window.localStorage.remove('fh_admin_token');
        apiClient.setToken(null);
        state = const AuthState();
      }
    }
  }

  Future<bool> loginAsTenant(String tenantId, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.loginTenant(tenantId, password);
      final token = result['token'] as String;
      final isSuperAdmin = result['is_super_admin'] as bool? ?? false;
      final licenseTier = result['license_tier'] as String?;

      // Store token
      html.window.localStorage['fh_admin_token'] = token;
      apiClient.setToken(token);

      state = AuthState(
        isAuthenticated: true,
        tenantId: result['tenant_id'] as String?,
        isSuperAdmin: isSuperAdmin,
        role: result['role'] as String? ?? 'admin',
        userId: result['user_id'] as String?,
        username: result['username'] as String?,
      );

      // Load license status after successful login
      _loadLicenseStatus(isSuperAdmin: isSuperAdmin, sessionTier: licenseTier);

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  /// Login as super admin using yaimbo-web email/password
  Future<bool> loginAsSuperAdminWithYaimbo(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.loginSuperAdminWithYaimbo(email, password);
      final token = result['token'] as String;
      final isSuperAdmin = result['is_super_admin'] as bool? ?? false;

      // Store token
      html.window.localStorage['fh_admin_token'] = token;
      apiClient.setToken(token);

      state = AuthState(
        isAuthenticated: true,
        tenantId: result['tenant_id'] as String?,
        isSuperAdmin: isSuperAdmin,
        role: 'admin', // Super admin always has admin role
      );

      // Load license status after successful login (super-admin can access full endpoint)
      _loadLicenseStatus(isSuperAdmin: isSuperAdmin);

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  /// Login as an operational user (team member)
  Future<bool> loginAsUser(String tenantId, String username, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final result = await apiClient.loginUser(tenantId, username, password);
      final token = result['token'] as String;
      final licenseTier = result['license_tier'] as String?;

      // Store token
      html.window.localStorage['fh_admin_token'] = token;
      apiClient.setToken(token);

      state = AuthState(
        isAuthenticated: true,
        tenantId: result['tenant_id'] as String?,
        isSuperAdmin: false,
        role: result['role'] as String?,
        userId: result['user_id'] as String?,
        username: result['username'] as String?,
      );

      // Load license status after successful login (tenant users use session tier)
      _loadLicenseStatus(isSuperAdmin: false, sessionTier: licenseTier);

      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
      return false;
    }
  }

  /// Refresh session from server (e.g., after invite validation or password set)
  Future<void> refreshSession() async {
    final token = html.window.localStorage['fh_admin_token'];
    if (token == null || token.isEmpty) return;

    try {
      final session = await apiClient.getSession();
      state = AuthState(
        isAuthenticated: true,
        tenantId: session['tenant_id'] as String?,
        isSuperAdmin: session['is_super_admin'] as bool? ?? false,
        role: session['role'] as String?,
        userId: session['user_id'] as String?,
        username: session['username'] as String?,
      );
    } catch (_) {
      // If refresh fails, clear the session
      html.window.localStorage.remove('fh_admin_token');
      apiClient.setToken(null);
      state = const AuthState();
    }
  }

  /// Set auth state from setup completion (auto-login after setup)
  void setTokenFromSetup(String token) {
    html.window.localStorage['fh_admin_token'] = token;
    apiClient.setToken(token);

    state = AuthState(
      isAuthenticated: true,
      tenantId: '__super__',
      isSuperAdmin: true,
      role: 'admin',
    );

    // Load license status after setup completes (super-admin can access full endpoint)
    _loadLicenseStatus(isSuperAdmin: true);
  }

  Future<void> logout() async {
    try {
      await apiClient.logout();
    } catch (_) {
      // Ignore errors on logout
    }

    html.window.localStorage.remove('fh_admin_token');
    apiClient.setToken(null);
    state = const AuthState();
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}

// Auth provider
final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AuthNotifier(apiClient, ref);
});

// Convenience providers
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authProvider).isAuthenticated;
});

final isSuperAdminProvider = Provider<bool>((ref) {
  return ref.watch(authProvider).isSuperAdmin;
});

final currentTenantIdProvider = Provider<String?>((ref) {
  return ref.watch(authProvider).tenantId;
});
