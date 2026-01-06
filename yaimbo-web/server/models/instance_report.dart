/// Instance report model for phone-home analytics
class InstanceReport {
  final String id;
  final String licenseId;
  final String instanceId;
  final DateTime reportedAt;
  final int domainCount;
  final int totalRequests;
  final int totalBytesIn;
  final int totalBytesOut;
  final List<DomainMetrics>? domains;

  InstanceReport({
    required this.id,
    required this.licenseId,
    required this.instanceId,
    required this.reportedAt,
    required this.domainCount,
    required this.totalRequests,
    required this.totalBytesIn,
    required this.totalBytesOut,
    this.domains,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'license_id': licenseId,
        'instance_id': instanceId,
        'reported_at': reportedAt.toIso8601String(),
        'domain_count': domainCount,
        'total_requests': totalRequests,
        'total_bytes_in': totalBytesIn,
        'total_bytes_out': totalBytesOut,
        'domains': domains?.map((d) => d.toJson()).toList(),
      };

  factory InstanceReport.fromJson(Map<String, dynamic> json) {
    return InstanceReport(
      id: json['id'] as String,
      licenseId: json['license_id'] as String,
      instanceId: json['instance_id'] as String,
      reportedAt: DateTime.parse(json['reported_at'] as String),
      domainCount: json['domain_count'] as int,
      totalRequests: json['total_requests'] as int,
      totalBytesIn: json['total_bytes_in'] as int,
      totalBytesOut: json['total_bytes_out'] as int,
      domains: (json['domains'] as List<dynamic>?)
          ?.map((d) => DomainMetrics.fromJson(d as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Per-domain metrics in a report
class DomainMetrics {
  final String name;
  final int requests;
  final int bytesIn;
  final int bytesOut;

  DomainMetrics({
    required this.name,
    required this.requests,
    required this.bytesIn,
    required this.bytesOut,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'requests': requests,
        'bytes_in': bytesIn,
        'bytes_out': bytesOut,
      };

  factory DomainMetrics.fromJson(Map<String, dynamic> json) {
    return DomainMetrics(
      name: json['name'] as String,
      requests: json['requests'] as int,
      bytesIn: json['bytes_in'] as int,
      bytesOut: json['bytes_out'] as int,
    );
  }
}
