import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'auth_provider.dart';

/// Billing configuration state
class BillingConfig {
  final bool enabled;
  final String currency;
  final bool bandwidthOverageEnabled;
  final int bandwidthOveragePricePerGb; // cents
  final bool rpsOverageEnabled;
  final int rpsOveragePricePer100Rps; // cents

  const BillingConfig({
    this.enabled = false,
    this.currency = 'USD',
    this.bandwidthOverageEnabled = false,
    this.bandwidthOveragePricePerGb = 0,
    this.rpsOverageEnabled = false,
    this.rpsOveragePricePer100Rps = 0,
  });

  BillingConfig copyWith({
    bool? enabled,
    String? currency,
    bool? bandwidthOverageEnabled,
    int? bandwidthOveragePricePerGb,
    bool? rpsOverageEnabled,
    int? rpsOveragePricePer100Rps,
  }) {
    return BillingConfig(
      enabled: enabled ?? this.enabled,
      currency: currency ?? this.currency,
      bandwidthOverageEnabled:
          bandwidthOverageEnabled ?? this.bandwidthOverageEnabled,
      bandwidthOveragePricePerGb:
          bandwidthOveragePricePerGb ?? this.bandwidthOveragePricePerGb,
      rpsOverageEnabled: rpsOverageEnabled ?? this.rpsOverageEnabled,
      rpsOveragePricePer100Rps:
          rpsOveragePricePer100Rps ?? this.rpsOveragePricePer100Rps,
    );
  }

  factory BillingConfig.fromJson(Map<String, dynamic> json) {
    return BillingConfig(
      enabled: json['enabled'] as bool? ?? false,
      currency: json['currency'] as String? ?? 'USD',
      bandwidthOverageEnabled:
          json['bandwidth_overage_enabled'] as bool? ?? false,
      bandwidthOveragePricePerGb:
          json['bandwidth_overage_price_per_gb'] as int? ?? 0,
      rpsOverageEnabled: json['rps_overage_enabled'] as bool? ?? false,
      rpsOveragePricePer100Rps:
          json['rps_overage_price_per_100_rps'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'currency': currency,
        'bandwidth_overage_enabled': bandwidthOverageEnabled,
        'bandwidth_overage_price_per_gb': bandwidthOveragePricePerGb,
        'rps_overage_enabled': rpsOverageEnabled,
        'rps_overage_price_per_100_rps': rpsOveragePricePer100Rps,
      };
}

/// Preset pricing info
class BillingPreset {
  final String level;
  final String name;
  final int price; // cents

  const BillingPreset({
    required this.level,
    required this.name,
    required this.price,
  });

  factory BillingPreset.fromJson(String level, Map<String, dynamic> json) {
    return BillingPreset(
      level: level,
      name: json['name'] as String? ?? 'Level $level',
      price: json['price'] as int? ?? 0,
    );
  }
}

/// Individual tenant billing data
class TenantBilling {
  final String tenantId;
  final String preset;
  final String presetName;
  final int presetPrice; // cents
  final int bandwidthUsedGb;
  final int bandwidthLimitGb;
  final int bandwidthOverageGb;
  final int bandwidthOverageCharge; // cents
  final int peakRps;
  final int rpsLimit;
  final int rpsOverage;
  final int rpsOverageCharge; // cents
  final int totalCharge; // cents
  final int calculatedAt; // unix timestamp

  const TenantBilling({
    required this.tenantId,
    required this.preset,
    required this.presetName,
    required this.presetPrice,
    required this.bandwidthUsedGb,
    required this.bandwidthLimitGb,
    required this.bandwidthOverageGb,
    required this.bandwidthOverageCharge,
    required this.peakRps,
    required this.rpsLimit,
    required this.rpsOverage,
    required this.rpsOverageCharge,
    required this.totalCharge,
    required this.calculatedAt,
  });

  factory TenantBilling.fromJson(Map<String, dynamic> json) {
    // Check if this is the export format (nested objects) or tenants format (flat)
    final preset = json['preset'];
    final isExportFormat = preset is Map;

    if (isExportFormat) {
      // Export format: nested objects with dollar amounts
      final presetMap = preset as Map<String, dynamic>;
      final bandwidth = json['bandwidth'] as Map<String, dynamic>? ?? {};
      final rps = json['rps'] as Map<String, dynamic>? ?? {};

      return TenantBilling(
        tenantId: json['tenant_id'] as String? ?? '',
        preset: presetMap['level'] as String? ?? 'custom',
        presetName: presetMap['name'] as String? ?? 'Custom',
        presetPrice: _dollarsToCents(presetMap['price']),
        bandwidthUsedGb: (bandwidth['used_gb'] as num?)?.toInt() ?? 0,
        bandwidthLimitGb: (bandwidth['limit_gb'] as num?)?.toInt() ?? 0,
        bandwidthOverageGb: (bandwidth['overage_gb'] as num?)?.toInt() ?? 0,
        bandwidthOverageCharge: _dollarsToCents(bandwidth['overage_charge']),
        peakRps: (rps['peak'] as num?)?.toInt() ?? 0,
        rpsLimit: (rps['limit'] as num?)?.toInt() ?? 0,
        rpsOverage: (rps['overage'] as num?)?.toInt() ?? 0,
        rpsOverageCharge: _dollarsToCents(rps['overage_charge']),
        totalCharge: _dollarsToCents(json['total']),
        calculatedAt: json['calculated_at'] as int? ?? 0,
      );
    }

    // Tenants format: flat keys with cent amounts
    return TenantBilling(
      tenantId: json['tenant_id'] as String? ?? '',
      preset: preset as String? ?? 'custom',
      presetName: json['preset_name'] as String? ?? 'Custom',
      presetPrice: json['preset_price'] as int? ?? 0,
      bandwidthUsedGb: json['bandwidth_used_gb'] as int? ?? 0,
      bandwidthLimitGb: json['bandwidth_limit_gb'] as int? ?? 0,
      bandwidthOverageGb: json['bandwidth_overage_gb'] as int? ?? 0,
      bandwidthOverageCharge: json['bandwidth_overage_charge'] as int? ?? 0,
      peakRps: json['peak_rps'] as int? ?? 0,
      rpsLimit: json['rps_limit'] as int? ?? 0,
      rpsOverage: json['rps_overage'] as int? ?? 0,
      rpsOverageCharge: json['rps_overage_charge'] as int? ?? 0,
      totalCharge: json['total_charge'] as int? ?? 0,
      calculatedAt: json['calculated_at'] as int? ?? 0,
    );
  }

  static int _dollarsToCents(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value * 100;
    if (value is double) return (value * 100).round();
    return 0;
  }

  /// Format price in dollars
  String formatPrice(int cents) {
    return '\$${(cents / 100).toStringAsFixed(2)}';
  }

  String get formattedPresetPrice => formatPrice(presetPrice);
  String get formattedBandwidthOverage => formatPrice(bandwidthOverageCharge);
  String get formattedRpsOverage => formatPrice(rpsOverageCharge);
  String get formattedTotal => formatPrice(totalCharge);
}

/// Invoice configuration for generating tenant invoices
class InvoiceConfig {
  final String companyName;
  final String companyAddress;
  final String companyEmail;
  final String companyPhone;
  final String taxId;
  final String logoUrl;
  final String invoicePrefix;
  final String paymentTerms;
  final String bankName;
  final String bankAccount;
  final String bankRouting;
  final String paymentInstructions;
  final String footerNotes;
  final bool autoSendEmails;

  const InvoiceConfig({
    this.companyName = '',
    this.companyAddress = '',
    this.companyEmail = '',
    this.companyPhone = '',
    this.taxId = '',
    this.logoUrl = '',
    this.invoicePrefix = 'INV-',
    this.paymentTerms = 'Due on receipt',
    this.bankName = '',
    this.bankAccount = '',
    this.bankRouting = '',
    this.paymentInstructions = '',
    this.footerNotes = '',
    this.autoSendEmails = false,
  });

  InvoiceConfig copyWith({
    String? companyName,
    String? companyAddress,
    String? companyEmail,
    String? companyPhone,
    String? taxId,
    String? logoUrl,
    String? invoicePrefix,
    String? paymentTerms,
    String? bankName,
    String? bankAccount,
    String? bankRouting,
    String? paymentInstructions,
    String? footerNotes,
    bool? autoSendEmails,
  }) {
    return InvoiceConfig(
      companyName: companyName ?? this.companyName,
      companyAddress: companyAddress ?? this.companyAddress,
      companyEmail: companyEmail ?? this.companyEmail,
      companyPhone: companyPhone ?? this.companyPhone,
      taxId: taxId ?? this.taxId,
      logoUrl: logoUrl ?? this.logoUrl,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      paymentTerms: paymentTerms ?? this.paymentTerms,
      bankName: bankName ?? this.bankName,
      bankAccount: bankAccount ?? this.bankAccount,
      bankRouting: bankRouting ?? this.bankRouting,
      paymentInstructions: paymentInstructions ?? this.paymentInstructions,
      footerNotes: footerNotes ?? this.footerNotes,
      autoSendEmails: autoSendEmails ?? this.autoSendEmails,
    );
  }

  factory InvoiceConfig.fromJson(Map<String, dynamic> json) {
    return InvoiceConfig(
      companyName: json['company_name'] as String? ?? '',
      companyAddress: json['company_address'] as String? ?? '',
      companyEmail: json['company_email'] as String? ?? '',
      companyPhone: json['company_phone'] as String? ?? '',
      taxId: json['tax_id'] as String? ?? '',
      logoUrl: json['logo_url'] as String? ?? '',
      invoicePrefix: json['invoice_prefix'] as String? ?? 'INV-',
      paymentTerms: json['payment_terms'] as String? ?? 'Due on receipt',
      bankName: json['bank_name'] as String? ?? '',
      bankAccount: json['bank_account'] as String? ?? '',
      bankRouting: json['bank_routing'] as String? ?? '',
      paymentInstructions: json['payment_instructions'] as String? ?? '',
      footerNotes: json['footer_notes'] as String? ?? '',
      autoSendEmails: json['auto_send_emails'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'company_name': companyName,
        'company_address': companyAddress,
        'company_email': companyEmail,
        'company_phone': companyPhone,
        'tax_id': taxId,
        'logo_url': logoUrl,
        'invoice_prefix': invoicePrefix,
        'payment_terms': paymentTerms,
        'bank_name': bankName,
        'bank_account': bankAccount,
        'bank_routing': bankRouting,
        'payment_instructions': paymentInstructions,
        'footer_notes': footerNotes,
        'auto_send_emails': autoSendEmails,
      };

  /// Check if all required fields are filled
  bool get isConfigured =>
      companyName.isNotEmpty && companyEmail.isNotEmpty;
}

/// Archived month summary
class ArchivedMonth {
  final int year;
  final int month;
  final String period;
  final int totalRevenue; // cents
  final int tenantCount;
  final int calculatedAt; // unix timestamp
  final String currency;

  const ArchivedMonth({
    required this.year,
    required this.month,
    required this.period,
    required this.totalRevenue,
    required this.tenantCount,
    required this.calculatedAt,
    required this.currency,
  });

  factory ArchivedMonth.fromJson(Map<String, dynamic> json) {
    return ArchivedMonth(
      year: json['year'] as int? ?? 0,
      month: json['month'] as int? ?? 0,
      period: json['period'] as String? ?? '',
      totalRevenue: json['total_revenue'] as int? ?? 0,
      tenantCount: json['tenant_count'] as int? ?? 0,
      calculatedAt: json['calculated_at'] as int? ?? 0,
      currency: json['currency'] as String? ?? 'USD',
    );
  }

  String get formattedRevenue => '\$${(totalRevenue / 100).toStringAsFixed(2)}';
}

/// Main billing state
class BillingState {
  final bool isLoading;
  final String? error;
  final BillingConfig config;
  final InvoiceConfig invoiceConfig;
  final Map<String, BillingPreset> presets; // level -> preset
  final List<TenantBilling> tenants;
  final int totalRevenue; // cents
  final int tenantCount;
  final int averageBill; // cents
  final String currency;
  final List<ArchivedMonth> history;
  final bool configDirty;
  final bool presetsDirty;
  final bool invoiceConfigDirty;

  const BillingState({
    this.isLoading = false,
    this.error,
    this.config = const BillingConfig(),
    this.invoiceConfig = const InvoiceConfig(),
    this.presets = const {},
    this.tenants = const [],
    this.totalRevenue = 0,
    this.tenantCount = 0,
    this.averageBill = 0,
    this.currency = 'USD',
    this.history = const [],
    this.configDirty = false,
    this.presetsDirty = false,
    this.invoiceConfigDirty = false,
  });

  BillingState copyWith({
    bool? isLoading,
    String? error,
    BillingConfig? config,
    InvoiceConfig? invoiceConfig,
    Map<String, BillingPreset>? presets,
    List<TenantBilling>? tenants,
    int? totalRevenue,
    int? tenantCount,
    int? averageBill,
    String? currency,
    List<ArchivedMonth>? history,
    bool? configDirty,
    bool? presetsDirty,
    bool? invoiceConfigDirty,
  }) {
    return BillingState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      config: config ?? this.config,
      invoiceConfig: invoiceConfig ?? this.invoiceConfig,
      presets: presets ?? this.presets,
      tenants: tenants ?? this.tenants,
      totalRevenue: totalRevenue ?? this.totalRevenue,
      tenantCount: tenantCount ?? this.tenantCount,
      averageBill: averageBill ?? this.averageBill,
      currency: currency ?? this.currency,
      history: history ?? this.history,
      configDirty: configDirty ?? this.configDirty,
      presetsDirty: presetsDirty ?? this.presetsDirty,
      invoiceConfigDirty: invoiceConfigDirty ?? this.invoiceConfigDirty,
    );
  }

  String get formattedTotalRevenue =>
      '\$${(totalRevenue / 100).toStringAsFixed(2)}';
  String get formattedAverageBill =>
      '\$${(averageBill / 100).toStringAsFixed(2)}';
}

/// Billing state notifier
class BillingNotifier extends StateNotifier<BillingState> {
  final ApiClient _apiClient;

  BillingNotifier(this._apiClient) : super(const BillingState());

  /// Load all billing data
  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      // Load config, presets, tenants, history, and invoice config in parallel
      final results = await Future.wait([
        _apiClient.getBillingConfig(),
        _apiClient.getBillingPresets(),
        _apiClient.getBillingTenants(),
        _apiClient.getBillingHistory(),
        _apiClient.getInvoiceConfig(),
      ]);

      final configResult = results[0];
      final presetsResult = results[1];
      final tenantsResult = results[2];
      final historyResult = results[3];
      final invoiceConfigResult = results[4];

      // Parse config
      final configJson =
          configResult['config'] as Map<String, dynamic>? ?? {};
      final config = BillingConfig.fromJson(configJson);

      // Parse invoice config
      final invoiceConfigJson =
          invoiceConfigResult['config'] as Map<String, dynamic>? ?? {};
      final invoiceConfig = InvoiceConfig.fromJson(invoiceConfigJson);

      // Parse presets
      final presetsJson =
          presetsResult['presets'] as Map<String, dynamic>? ?? {};
      final presets = <String, BillingPreset>{};
      for (final entry in presetsJson.entries) {
        presets[entry.key] = BillingPreset.fromJson(
          entry.key,
          entry.value as Map<String, dynamic>,
        );
      }

      // Parse tenants
      final tenantsJson = tenantsResult['tenants'] as List<dynamic>? ?? [];
      final tenants = tenantsJson
          .map((t) => TenantBilling.fromJson(t as Map<String, dynamic>))
          .toList();

      // Parse history
      final historyJson = historyResult['history'] as List<dynamic>? ?? [];
      final history = historyJson
          .map((h) => ArchivedMonth.fromJson(h as Map<String, dynamic>))
          .toList();

      state = state.copyWith(
        isLoading: false,
        config: config,
        invoiceConfig: invoiceConfig,
        presets: presets,
        tenants: tenants,
        totalRevenue: tenantsResult['total_revenue'] as int? ?? 0,
        tenantCount: tenantsResult['tenant_count'] as int? ?? 0,
        averageBill: tenantsResult['average_bill'] as int? ?? 0,
        currency: tenantsResult['currency'] as String? ?? 'USD',
        history: history,
        configDirty: false,
        presetsDirty: false,
        invoiceConfigDirty: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// Update config field locally (marks dirty)
  void updateConfig(BillingConfig config) {
    state = state.copyWith(config: config, configDirty: true);
  }

  /// Update preset price locally (marks dirty)
  void updatePresetPrice(String level, int price) {
    final preset = state.presets[level];
    if (preset == null) return;

    final updated = BillingPreset(
      level: level,
      name: preset.name,
      price: price,
    );
    final newPresets = Map<String, BillingPreset>.from(state.presets);
    newPresets[level] = updated;
    state = state.copyWith(presets: newPresets, presetsDirty: true);
  }

  /// Save config to server
  Future<void> saveConfig() async {
    try {
      await _apiClient.updateBillingConfig(state.config.toJson());
      state = state.copyWith(configDirty: false);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Save presets to server
  Future<void> savePresets() async {
    try {
      final prices = <String, int>{};
      for (final entry in state.presets.entries) {
        prices[entry.key] = entry.value.price;
      }
      await _apiClient.updateBillingPresets(prices);
      state = state.copyWith(presetsDirty: false);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Update invoice config locally (marks dirty)
  void updateInvoiceConfig(InvoiceConfig config) {
    state = state.copyWith(invoiceConfig: config, invoiceConfigDirty: true);
  }

  /// Save invoice config to server
  Future<void> saveInvoiceConfig() async {
    try {
      await _apiClient.updateInvoiceConfig(state.invoiceConfig.toJson());
      state = state.copyWith(invoiceConfigDirty: false);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Recalculate all tenant bills
  Future<void> recalculate() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _apiClient.calculateBilling();
      // Reload tenants after calculation
      final tenantsResult = await _apiClient.getBillingTenants();

      final tenantsJson = tenantsResult['tenants'] as List<dynamic>? ?? [];
      final tenants = tenantsJson
          .map((t) => TenantBilling.fromJson(t as Map<String, dynamic>))
          .toList();

      state = state.copyWith(
        isLoading: false,
        tenants: tenants,
        totalRevenue: tenantsResult['total_revenue'] as int? ?? 0,
        tenantCount: tenantsResult['tenant_count'] as int? ?? 0,
        averageBill: tenantsResult['average_bill'] as int? ?? 0,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Archive current month
  Future<void> archiveMonth() async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      await _apiClient.archiveBillingMonth();
      // Reload history
      final historyResult = await _apiClient.getBillingHistory();
      final historyJson = historyResult['history'] as List<dynamic>? ?? [];
      final history = historyJson
          .map((h) => ArchivedMonth.fromJson(h as Map<String, dynamic>))
          .toList();

      state = state.copyWith(isLoading: false, history: history);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Export billing data
  Future<String> exportCsv({String period = 'current'}) async {
    final response =
        await _apiClient.exportBilling(format: 'csv', period: period);
    return response;
  }

  Future<Map<String, dynamic>> exportJson({String period = 'current'}) async {
    final response =
        await _apiClient.exportBillingJson(format: 'json', period: period);
    return response;
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Send invoice email to a specific tenant
  ///
  /// Returns a result map with 'success' and optional 'error' message.
  Future<Map<String, dynamic>> sendInvoice(String tenantId,
      {String period = 'current'}) async {
    try {
      final result = await _apiClient.sendInvoice(tenantId, period: period);
      return {'success': true, 'message': result['message'] ?? 'Invoice sent'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Send invoices to all tenants with configured email
  ///
  /// Returns a result map with counts of sent, failed, and skipped.
  Future<Map<String, dynamic>> sendAllInvoices({String period = 'current'}) async {
    try {
      final result = await _apiClient.sendAllInvoices(period: period);
      return {
        'success': true,
        'sent': result['sent'] ?? 0,
        'failed': result['failed'] ?? 0,
        'skipped': result['skipped'] ?? 0,
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }
}

/// Billing provider
final billingProvider =
    StateNotifierProvider<BillingNotifier, BillingState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return BillingNotifier(apiClient);
});
