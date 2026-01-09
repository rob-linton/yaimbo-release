/// Attack report model for security analytics
class AttackReport {
  final String id;
  final String? licenseId;
  final String instanceId;
  final DateTime reportedAt;
  final int periodHours;

  final int botBlocked;
  final int wafBlocked;
  final int wafWarned;
  final int dosBlocked;
  final int dosThrottled;

  final Map<String, int>? botByCategory;
  final Map<String, int>? wafByCategory;
  final List<AttackOrigin>? attackOrigins;

  AttackReport({
    required this.id,
    this.licenseId,
    required this.instanceId,
    required this.reportedAt,
    required this.periodHours,
    required this.botBlocked,
    required this.wafBlocked,
    required this.wafWarned,
    required this.dosBlocked,
    required this.dosThrottled,
    this.botByCategory,
    this.wafByCategory,
    this.attackOrigins,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'license_id': licenseId,
        'instance_id': instanceId,
        'reported_at': reportedAt.toIso8601String(),
        'period_hours': periodHours,
        'bot_blocked': botBlocked,
        'waf_blocked': wafBlocked,
        'waf_warned': wafWarned,
        'dos_blocked': dosBlocked,
        'dos_throttled': dosThrottled,
        'bot_by_category': botByCategory,
        'waf_by_category': wafByCategory,
        'attack_origins': attackOrigins?.map((o) => o.toJson()).toList(),
      };

  factory AttackReport.fromJson(Map<String, dynamic> json) {
    return AttackReport(
      id: json['id'] as String,
      licenseId: json['license_id'] as String?,
      instanceId: json['instance_id'] as String,
      reportedAt: DateTime.parse(json['reported_at'] as String),
      periodHours: json['period_hours'] as int? ?? 1,
      botBlocked: json['bot_blocked'] as int? ?? 0,
      wafBlocked: json['waf_blocked'] as int? ?? 0,
      wafWarned: json['waf_warned'] as int? ?? 0,
      dosBlocked: json['dos_blocked'] as int? ?? 0,
      dosThrottled: json['dos_throttled'] as int? ?? 0,
      botByCategory: (json['bot_by_category'] as Map<String, dynamic>?)
          ?.map((k, v) => MapEntry(k, v as int)),
      wafByCategory: (json['waf_by_category'] as Map<String, dynamic>?)
          ?.map((k, v) => MapEntry(k, v as int)),
      attackOrigins: (json['attack_origins'] as List<dynamic>?)
          ?.map((o) => AttackOrigin.fromJson(o as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Attack origin with city-level geolocation
class AttackOrigin {
  final String city;
  final String country;
  final double lat;
  final double lon;
  final int botCount;
  final int wafCount;
  final int dosCount;

  AttackOrigin({
    required this.city,
    required this.country,
    required this.lat,
    required this.lon,
    required this.botCount,
    required this.wafCount,
    required this.dosCount,
  });

  int get total => botCount + wafCount + dosCount;

  Map<String, dynamic> toJson() => {
        'city': city,
        'country': country,
        'lat': lat,
        'lon': lon,
        'bot': botCount,
        'waf': wafCount,
        'dos': dosCount,
      };

  factory AttackOrigin.fromJson(Map<String, dynamic> json) {
    return AttackOrigin(
      city: json['city'] as String? ?? 'Unknown',
      country: json['country'] as String? ?? 'XX',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
      botCount: json['bot'] as int? ?? 0,
      wafCount: json['waf'] as int? ?? 0,
      dosCount: json['dos'] as int? ?? 0,
    );
  }
}
