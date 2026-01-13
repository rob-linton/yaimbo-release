class Tenant {
  final String id;
  final bool enabled;
  final String status;
  final int? createdAt;
  final Map<String, String> metadata;
  final Map<String, String> config;
  final Map<String, String> quota;
  final List<TenantRoute> routes;
  final List<String> domains;
  final bool hasPassword;

  Tenant({
    required this.id,
    this.enabled = true,
    this.status = 'active',
    this.createdAt,
    this.metadata = const {},
    this.config = const {},
    this.quota = const {},
    this.routes = const [],
    this.domains = const [],
    this.hasPassword = false,
  });

  factory Tenant.fromJson(Map<String, dynamic> json) {
    return Tenant(
      id: json['id'] as String,
      enabled: json['enabled'] as bool? ?? true,
      status: json['status'] as String? ?? 'active',
      createdAt: json['created_at'] as int?,
      metadata: _toStringMap(json['metadata']),
      config: _toStringMap(json['config']),
      quota: _toStringMap(json['quota']),
      routes: (json['routes'] as List<dynamic>?)
              ?.map((r) => TenantRoute.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [],
      domains: (json['domains'] as List<dynamic>?)?.cast<String>() ?? [],
      hasPassword: json['has_password'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'enabled': enabled,
        'status': status,
        'created_at': createdAt,
        'metadata': metadata,
        'config': config,
        'quota': quota,
        'routes': routes.map((r) => r.toJson()).toList(),
        'domains': domains,
        'has_password': hasPassword,
      };

  Tenant copyWith({
    String? id,
    bool? enabled,
    String? status,
    int? createdAt,
    Map<String, String>? metadata,
    Map<String, String>? config,
    Map<String, String>? quota,
    List<TenantRoute>? routes,
    List<String>? domains,
    bool? hasPassword,
  }) {
    return Tenant(
      id: id ?? this.id,
      enabled: enabled ?? this.enabled,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      metadata: metadata ?? this.metadata,
      config: config ?? this.config,
      quota: quota ?? this.quota,
      routes: routes ?? this.routes,
      domains: domains ?? this.domains,
      hasPassword: hasPassword ?? this.hasPassword,
    );
  }

  static Map<String, String> _toStringMap(dynamic value) {
    if (value == null) return {};
    if (value is Map<String, dynamic>) {
      return value.map((k, v) => MapEntry(k, v.toString()));
    }
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    return {};
  }

  // Computed properties
  String get displayName => metadata['company_name']?.isNotEmpty == true
      ? metadata['company_name']!
      : id;

  String? get contactEmail => metadata['contact_email'];

  String get quotaPreset => metadata['quota_preset'] ?? '1';

  DateTime? get createdAtDateTime =>
      createdAt != null ? DateTime.fromMillisecondsSinceEpoch(createdAt! * 1000) : null;

  int get routeCount => routes.length;

  int get domainCount => domains.length;
}

class TenantRoute {
  final String id;
  final String host;
  final String pathPrefix;
  final List<Upstream> upstreams;
  final String? healthCheckPath;
  final int? healthCheckInterval;
  final int priority;
  final bool enabled;

  TenantRoute({
    required this.id,
    this.host = '*',
    this.pathPrefix = '/',
    this.upstreams = const [],
    this.healthCheckPath,
    this.healthCheckInterval,
    this.priority = 0,
    this.enabled = true,
  });

  factory TenantRoute.fromJson(Map<String, dynamic> json) {
    print('[DEBUG] TenantRoute.fromJson - json keys: ${json.keys.toList()}');
    print('[DEBUG] TenantRoute.fromJson - upstreams raw: ${json['upstreams']}');
    print('[DEBUG] TenantRoute.fromJson - upstreams type: ${json['upstreams']?.runtimeType}');

    final upstreamsList = json['upstreams'] as List<dynamic>?;
    final parsedUpstreams = upstreamsList
            ?.map((u) => Upstream.fromJson(u as Map<String, dynamic>))
            .toList() ??
        [];

    print('[DEBUG] TenantRoute.fromJson - parsed ${parsedUpstreams.length} upstreams');

    return TenantRoute(
      id: json['id'] as String,
      host: json['host'] as String? ?? '*',
      pathPrefix: json['path_prefix'] as String? ?? '/',
      upstreams: parsedUpstreams,
      healthCheckPath: json['health_check_path'] as String?,
      healthCheckInterval: json['health_check_interval'] as int?,
      priority: json['priority'] as int? ?? 0,
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'host': host,
        'path_prefix': pathPrefix,
        'upstreams': upstreams.map((u) => u.toJson()).toList(),
        'health_check_path': healthCheckPath,
        'health_check_interval': healthCheckInterval,
        'priority': priority,
        'enabled': enabled,
      };

  TenantRoute copyWith({
    String? id,
    String? host,
    String? pathPrefix,
    List<Upstream>? upstreams,
    String? healthCheckPath,
    int? healthCheckInterval,
    int? priority,
    bool? enabled,
  }) {
    return TenantRoute(
      id: id ?? this.id,
      host: host ?? this.host,
      pathPrefix: pathPrefix ?? this.pathPrefix,
      upstreams: upstreams ?? this.upstreams,
      healthCheckPath: healthCheckPath ?? this.healthCheckPath,
      healthCheckInterval: healthCheckInterval ?? this.healthCheckInterval,
      priority: priority ?? this.priority,
      enabled: enabled ?? this.enabled,
    );
  }

  String get displayPath => '$host$pathPrefix';

  bool get hasHealthCheck => healthCheckPath != null && healthCheckPath!.isNotEmpty;
}

class Upstream {
  final String url;
  final int weight;

  Upstream({
    required this.url,
    this.weight = 100,
  });

  factory Upstream.fromJson(Map<String, dynamic> json) {
    print('[DEBUG] Upstream.fromJson - json: $json');
    print('[DEBUG] Upstream.fromJson - weight type: ${json['weight']?.runtimeType}');
    return Upstream(
      url: json['url'] as String,
      weight: _toInt(json['weight']) ?? 100,
    );
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'weight': weight,
      };

  Upstream copyWith({
    String? url,
    int? weight,
  }) {
    return Upstream(
      url: url ?? this.url,
      weight: weight ?? this.weight,
    );
  }
}

// Tenant status enum for filtering
enum TenantStatus {
  all,
  active,
  suspended,
  pending,
  archived;

  String get displayName {
    switch (this) {
      case TenantStatus.all:
        return 'All';
      case TenantStatus.active:
        return 'Active';
      case TenantStatus.suspended:
        return 'Suspended';
      case TenantStatus.pending:
        return 'Pending';
      case TenantStatus.archived:
        return 'Archived';
    }
  }

  static TenantStatus fromString(String value) {
    return TenantStatus.values.firstWhere(
      (s) => s.name == value.toLowerCase(),
      orElse: () => TenantStatus.active,
    );
  }
}
