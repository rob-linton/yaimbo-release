import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';

import '../auth_service.dart';
import '../redis_service.dart';
import '../middleware/auth_middleware.dart';

/// Whitelist entry with metadata
class WhitelistEntry {
  final String type; // 'ip' or 'cidr'
  final String value;
  final String? note;
  final DateTime? addedAt;
  final String? addedBy;

  WhitelistEntry({
    required this.type,
    required this.value,
    this.note,
    this.addedAt,
    this.addedBy,
  });

  String get entry => '$type:$value';

  Map<String, dynamic> toJson() => {
        'type': type,
        'value': value,
        'entry': entry,
        if (note != null) 'note': note,
        if (addedAt != null) 'added_at': addedAt!.toIso8601String(),
        if (addedBy != null) 'added_by': addedBy,
      };
}

class WhitelistHandlers {
  final RedisService redisService;
  final AuthService authService;

  WhitelistHandlers({
    required this.redisService,
    required this.authService,
  });

  /// Validate an IPv4 address
  bool _isValidIPv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }

  /// Validate an IPv6 address (simplified check)
  bool _isValidIPv6(String ip) {
    // Simple validation: contains colons and hex digits
    if (!ip.contains(':')) return false;
    // Remove leading/trailing brackets if present
    final cleaned = ip.replaceAll('[', '').replaceAll(']', '');
    final parts = cleaned.split(':');
    if (parts.length < 2 || parts.length > 8) return false;
    for (final part in parts) {
      if (part.isEmpty) continue; // Allow :: compression
      if (part.length > 4) return false;
      if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(part)) return false;
    }
    return true;
  }

  /// Validate IP address (v4 or v6)
  bool _isValidIP(String ip) {
    return _isValidIPv4(ip) || _isValidIPv6(ip);
  }

  /// Validate CIDR notation and return normalized form
  /// Returns (isValid, normalizedCidr, errorMessage, addressCount)
  (bool, String?, String?, int) _validateCIDR(String cidr) {
    final parts = cidr.split('/');
    if (parts.length != 2) {
      return (false, null, 'Invalid format. Use IP/prefix (e.g., 10.0.0.0/8)', 0);
    }

    final ip = parts[0];
    final prefixStr = parts[1];
    final prefix = int.tryParse(prefixStr);

    if (_isValidIPv4(ip)) {
      if (prefix == null || prefix < 0 || prefix > 32) {
        return (false, null, 'Prefix must be 0-32 for IPv4', 0);
      }
      // Check if IP is the network address for this prefix
      final ipParts = ip.split('.').map(int.parse).toList();
      final ipNum = (ipParts[0] << 24) | (ipParts[1] << 16) | (ipParts[2] << 8) | ipParts[3];
      final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
      final networkNum = ipNum & mask;

      if (ipNum != networkNum) {
        // Suggest the correct network address
        final correctedParts = [
          (networkNum >> 24) & 0xFF,
          (networkNum >> 16) & 0xFF,
          (networkNum >> 8) & 0xFF,
          networkNum & 0xFF,
        ];
        final suggested = '${correctedParts.join('.')}/$prefix';
        return (false, null, 'Invalid network address. Did you mean $suggested?', 0);
      }

      final addressCount = pow(2, 32 - prefix).toInt();
      return (true, '$ip/$prefix', null, addressCount);
    } else if (_isValidIPv6(ip)) {
      if (prefix == null || prefix < 0 || prefix > 128) {
        return (false, null, 'Prefix must be 0-128 for IPv6', 0);
      }
      // For IPv6, we'll trust the user knows the network address
      // Full validation would require BigInt math
      final addressCount = prefix >= 64 ? pow(2, 128 - prefix).toInt() : -1; // -1 means "huge"
      return (true, '$ip/$prefix', null, addressCount);
    }

    return (false, null, 'Invalid IP address in CIDR', 0);
  }

  /// GET `/api/tenants/{id}/whitelist` - Get all whitelist entries
  Future<Response> getWhitelist(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;

    // Get all entries
    final entries = await redisService.smembers('fh:tenant:$id:whitelist');

    // Get metadata for each entry
    final result = <Map<String, dynamic>>[];
    for (final entry in entries) {
      final parts = entry.split(':');
      if (parts.length < 2) continue;

      final type = parts[0];
      final value = parts.sublist(1).join(':'); // Handle IPv6 with colons

      // Get metadata if exists
      final metadataJson = await redisService.hget(
        'fh:tenant:$id:whitelist:metadata',
        entry,
      );

      Map<String, dynamic>? metadata;
      if (metadataJson != null) {
        try {
          metadata = jsonDecode(metadataJson) as Map<String, dynamic>;
        } catch (_) {}
      }

      final entryData = <String, dynamic>{
        'type': type,
        'value': value,
        'entry': entry,
      };

      if (metadata != null) {
        if (metadata['note'] != null) entryData['note'] = metadata['note'];
        if (metadata['added_at'] != null) entryData['added_at'] = metadata['added_at'];
        if (metadata['added_by'] != null) entryData['added_by'] = metadata['added_by'];
      }

      // Add address count for CIDR
      if (type == 'cidr') {
        final (isValid, _, _, addressCount) = _validateCIDR(value);
        if (isValid) {
          entryData['address_count'] = addressCount;
        }
      }

      result.add(entryData);
    }

    // Sort: IPs first, then CIDRs
    result.sort((a, b) {
      final typeCompare = (a['type'] as String).compareTo(b['type'] as String);
      if (typeCompare != 0) return typeCompare;
      return (a['value'] as String).compareTo(b['value'] as String);
    });

    return Response.ok(
      jsonEncode({
        'entries': result,
        'count': result.length,
        'ip_count': result.where((e) => e['type'] == 'ip').length,
        'cidr_count': result.where((e) => e['type'] == 'cidr').length,
      }),
      headers: {'content-type': 'application/json'},
    );
  }

  /// POST `/api/tenants/{id}/whitelist` - Add whitelist entry
  Future<Response> addEntry(Request request, String id) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final type = json['type'] as String?;
      final value = json['value'] as String?;
      final note = json['note'] as String?;

      if (type == null || value == null) {
        return Response(400,
            body: jsonEncode({'error': 'type and value are required'}));
      }

      if (!['ip', 'cidr'].contains(type)) {
        return Response(400,
            body: jsonEncode({'error': 'type must be ip or cidr'}));
      }

      String normalizedValue = value.trim();
      int? addressCount;

      // Validate based on type
      if (type == 'ip') {
        if (!_isValidIP(normalizedValue)) {
          return Response(400,
              body: jsonEncode({'error': 'Invalid IP address format'}));
        }
      } else if (type == 'cidr') {
        final (isValid, normalized, errorMsg, count) = _validateCIDR(normalizedValue);
        if (!isValid) {
          return Response(400, body: jsonEncode({'error': errorMsg}));
        }
        normalizedValue = normalized!;
        addressCount = count;
      }

      final entry = '$type:$normalizedValue';

      // Check if already exists
      final exists = await redisService.sismember('fh:tenant:$id:whitelist', entry);
      if (exists) {
        return Response(409,
            body: jsonEncode({'error': 'Entry already exists', 'entry': entry}));
      }

      // Check if IP is covered by existing CIDR
      if (type == 'ip') {
        final existingEntries = await redisService.smembers('fh:tenant:$id:whitelist');
        for (final existing in existingEntries) {
          if (existing.startsWith('cidr:')) {
            final cidr = existing.substring(5);
            if (_ipInCidr(normalizedValue, cidr)) {
              return Response(409,
                  body: jsonEncode({
                    'error': 'IP is already covered by CIDR range $cidr',
                    'covered_by': cidr,
                  }));
            }
          }
        }
      }

      // Add to whitelist set
      await redisService.sadd('fh:tenant:$id:whitelist', entry);

      // Store metadata
      final session = getSession(request);
      final metadata = {
        'added_at': DateTime.now().toIso8601String(),
        'added_by': session?.isSuperAdmin == true ? 'admin' : session?.tenantId ?? 'unknown',
        if (note != null && note.isNotEmpty) 'note': note,
      };
      await redisService.hset(
        'fh:tenant:$id:whitelist:metadata',
        entry,
        jsonEncode(metadata),
      );

      // Publish update notification for fh-client
      await redisService.publish('fh:routes:updates', jsonEncode({
        'action': 'whitelist_added',
        'tenant_id': id,
        'entry': entry,
      }));

      return Response.ok(
        jsonEncode({
          'added': true,
          'entry': entry,
          'type': type,
          'value': normalizedValue,
          if (addressCount != null) 'address_count': addressCount,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// DELETE `/api/tenants/{id}/whitelist/{entry}` - Remove whitelist entry
  Future<Response> removeEntry(Request request, String id, String entry) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // URL decode the entry
    final decodedEntry = Uri.decodeComponent(entry);

    // Check if exists
    final exists = await redisService.sismember('fh:tenant:$id:whitelist', decodedEntry);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Entry not found'}));
    }

    // Remove from set
    await redisService.srem('fh:tenant:$id:whitelist', decodedEntry);

    // Remove metadata
    await redisService.hdel('fh:tenant:$id:whitelist:metadata', decodedEntry);

    // Publish update notification for fh-client
    await redisService.publish('fh:routes:updates', jsonEncode({
      'action': 'whitelist_removed',
      'tenant_id': id,
      'entry': decodedEntry,
    }));

    return Response.ok(
      jsonEncode({'removed': true, 'entry': decodedEntry}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// PUT `/api/tenants/{id}/whitelist/{entry}` - Update entry metadata
  Future<Response> updateEntry(Request request, String id, String entry) async {
    final accessCheck = checkTenantAccess(request, id);
    if (accessCheck != null) return accessCheck;
    final writeCheck = checkWriteAccess(request);
    if (writeCheck != null) return writeCheck;

    // URL decode the entry
    final decodedEntry = Uri.decodeComponent(entry);

    // Check if exists
    final exists = await redisService.sismember('fh:tenant:$id:whitelist', decodedEntry);
    if (!exists) {
      return Response(404, body: jsonEncode({'error': 'Entry not found'}));
    }

    try {
      final body = await request.readAsString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final note = json['note'] as String?;

      // Get existing metadata
      final existingJson = await redisService.hget(
        'fh:tenant:$id:whitelist:metadata',
        decodedEntry,
      );

      Map<String, dynamic> metadata = {};
      if (existingJson != null) {
        try {
          metadata = jsonDecode(existingJson) as Map<String, dynamic>;
        } catch (_) {}
      }

      // Update note
      if (note != null) {
        if (note.isEmpty) {
          metadata.remove('note');
        } else {
          metadata['note'] = note;
        }
      }

      // Save updated metadata
      await redisService.hset(
        'fh:tenant:$id:whitelist:metadata',
        decodedEntry,
        jsonEncode(metadata),
      );

      return Response.ok(
        jsonEncode({'updated': true, 'entry': decodedEntry}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response(400, body: jsonEncode({'error': 'Invalid request: $e'}));
    }
  }

  /// Check if IP is in CIDR range
  bool _ipInCidr(String ip, String cidr) {
    final parts = cidr.split('/');
    if (parts.length != 2) return false;

    final networkIp = parts[0];
    final prefix = int.tryParse(parts[1]);
    if (prefix == null) return false;

    // Only handle IPv4 for simplicity in Dart
    if (!_isValidIPv4(ip) || !_isValidIPv4(networkIp)) return false;

    final ipParts = ip.split('.').map(int.parse).toList();
    final networkParts = networkIp.split('.').map(int.parse).toList();

    final ipNum = (ipParts[0] << 24) | (ipParts[1] << 16) | (ipParts[2] << 8) | ipParts[3];
    final networkNum = (networkParts[0] << 24) | (networkParts[1] << 16) | (networkParts[2] << 8) | networkParts[3];
    final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;

    return (ipNum & mask) == (networkNum & mask);
  }

  /// Check if an IP is whitelisted (including CIDR ranges)
  /// Used by other handlers to check whitelist status
  Future<bool> isWhitelisted(String tenantId, String ip) async {
    final entries = await redisService.smembers('fh:tenant:$tenantId:whitelist');

    for (final entry in entries) {
      if (entry.startsWith('ip:')) {
        if (entry.substring(3) == ip) return true;
      } else if (entry.startsWith('cidr:')) {
        if (_ipInCidr(ip, entry.substring(5))) return true;
      }
    }

    return false;
  }
}
