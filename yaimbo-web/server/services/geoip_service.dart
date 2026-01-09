import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';

/// City lookup result from GeoIP database.
class CityLookupResult {
  final String city;
  final String country;
  final double lat;
  final double lon;

  CityLookupResult({
    required this.city,
    required this.country,
    required this.lat,
    required this.lon,
  });

  Map<String, dynamic> toJson() => {
    'city': city,
    'country': country,
    'lat': lat,
    'lon': lon,
  };

  @override
  String toString() => 'CityLookupResult($city, $country, $lat, $lon)';
}

/// GeoIP service for city-level IP geolocation.
///
/// Uses MaxMind GeoLite2-City database for lookups.
/// Results are cached in an LRU cache for performance.
class GeoIpService {
  /// MaxMind credentials
  String? _accountId;
  String? _licenseKey;

  /// Parsed MMDB database
  _MmdbCityParser? _parser;

  /// LRU cache for lookup results (IP -> CityLookupResult)
  final _cache = _LruCache<String, CityLookupResult?>(maxSize: 10000);

  /// Database file path
  String? _dbPath;

  /// Database status
  String status = 'not_configured';
  String? error;
  DateTime? lastUpdated;

  GeoIpService();

  /// Get configured account ID (read-only).
  String? get accountId => _accountId;

  /// Get configured license key (read-only).
  String? get licenseKey => _licenseKey;

  /// Configure MaxMind credentials.
  void configure({required String accountId, required String licenseKey}) {
    _accountId = accountId;
    _licenseKey = licenseKey;
  }

  /// Check if the database is loaded and ready.
  bool get isReady => _parser != null && status == 'ready';

  /// Download GeoLite2-City database from MaxMind.
  Future<void> downloadDatabase() async {
    if (_accountId == null || _licenseKey == null) {
      throw StateError('MaxMind credentials not configured');
    }

    status = 'downloading';
    error = null;

    try {
      final url = Uri.parse(
        'https://download.maxmind.com/geoip/databases/GeoLite2-City/download'
        '?suffix=tar.gz',
      );

      final credentials = base64Encode(utf8.encode('$_accountId:$_licenseKey'));
      final response = await http.get(
        url,
        headers: {'Authorization': 'Basic $credentials'},
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to download: HTTP ${response.statusCode}');
      }

      // Create temp directory for database
      final tempDir = await Directory.systemTemp.createTemp('geoip_');

      // Extract the .mmdb file from tar.gz
      final gzBytes = GZipDecoder().decodeBytes(response.bodyBytes);
      final tarArchive = TarDecoder().decodeBytes(gzBytes);

      for (final file in tarArchive) {
        if (file.name.endsWith('.mmdb')) {
          final mmdbFile = File('${tempDir.path}/GeoLite2-City.mmdb');
          await mmdbFile.writeAsBytes(file.content as List<int>);
          _dbPath = mmdbFile.path;
          break;
        }
      }

      if (_dbPath == null) {
        throw Exception('No .mmdb file found in archive');
      }

      status = 'downloaded';
      // ignore: avoid_print
      print('[GeoIP] Downloaded database to $_dbPath');
    } catch (e) {
      status = 'error';
      error = 'Download failed: $e';
      rethrow;
    }
  }

  /// Load the database into memory.
  Future<void> loadDatabase() async {
    if (_dbPath == null) {
      throw StateError('Database not downloaded');
    }

    status = 'loading';
    error = null;

    try {
      final bytes = await File(_dbPath!).readAsBytes();
      _parser = _MmdbCityParser(Uint8List.fromList(bytes));
      _cache.clear();

      status = 'ready';
      lastUpdated = DateTime.now();
      // ignore: avoid_print
      print('[GeoIP] Loaded city database, ready for lookups');
    } catch (e) {
      status = 'error';
      error = 'Load failed: $e';
      rethrow;
    }
  }

  /// Download and load database in one step.
  Future<void> downloadAndLoad() async {
    await downloadDatabase();
    await loadDatabase();
  }

  /// Look up city information for an IP address.
  /// Returns null if IP not found or database not loaded.
  CityLookupResult? lookupCity(String ip) {
    if (_parser == null) return null;

    // Check cache first
    if (_cache.containsKey(ip)) {
      return _cache.get(ip);
    }

    // Perform lookup
    final result = _parser!.lookup(ip);

    // Cache result (including null for not-found IPs)
    _cache.put(ip, result);

    return result;
  }

  /// Get cache statistics.
  Map<String, dynamic> getCacheStats() => {
    'size': _cache.length,
    'maxSize': _cache.maxSize,
    'hitRate': _cache.hitRate,
  };
}

/// MMDB parser optimized for direct IP lookups (not iteration).
///
/// Implements the MMDB spec: https://maxmind.github.io/MaxMind-DB/
class _MmdbCityParser {
  final Uint8List _data;

  // Metadata fields
  late final int _nodeCount;
  late final int _recordSize;
  late final int _ipVersion;
  late final int _nodeByteSize;
  late final int _searchTreeSize;
  late final int _dataSectionStart;

  // Metadata marker: \xab\xcd\xefMaxMind.com
  static final List<int> _metadataMarker = [
    0xab, 0xcd, 0xef,
    ...utf8.encode('MaxMind.com'),
  ];

  _MmdbCityParser(this._data) {
    _parseMetadata();
  }

  void _parseMetadata() {
    final markerStart = _findMetadataMarker();
    if (markerStart == -1) {
      throw FormatException('MMDB metadata marker not found');
    }

    final metadataOffset = markerStart + _metadataMarker.length;
    final metadata = _parseDataSection(metadataOffset);

    if (metadata is! Map) {
      throw FormatException('MMDB metadata is not a map');
    }

    _nodeCount = metadata['node_count'] as int? ?? 0;
    _recordSize = metadata['record_size'] as int? ?? 0;
    _ipVersion = metadata['ip_version'] as int? ?? 4;

    if (_recordSize != 24 && _recordSize != 28 && _recordSize != 32) {
      throw FormatException('Unsupported record size: $_recordSize');
    }

    _nodeByteSize = (_recordSize * 2) ~/ 8;
    _searchTreeSize = _nodeCount * _nodeByteSize;
    _dataSectionStart = _searchTreeSize + 16;
  }

  int _findMetadataMarker() {
    outer:
    for (int i = _data.length - _metadataMarker.length; i >= 0; i--) {
      for (int j = 0; j < _metadataMarker.length; j++) {
        if (_data[i + j] != _metadataMarker[j]) {
          continue outer;
        }
      }
      return i;
    }
    return -1;
  }

  /// Look up an IP address and return city information.
  CityLookupResult? lookup(String ipStr) {
    final ip = InternetAddress.tryParse(ipStr);
    if (ip == null) return null;

    final ipBytes = ip.rawAddress;
    final isIpv4 = ipBytes.length == 4;

    // For IPv6 databases with IPv4 lookups, we need to traverse
    // through the IPv4-mapped address space
    var nodeIndex = 0;

    // If this is an IPv6 database and we have an IPv4 address,
    // we need to traverse 96 bits of zeros first, then 32 bits of the IPv4
    if (_ipVersion == 6 && isIpv4) {
      // Traverse 96 zero bits to get to IPv4-mapped space
      for (var i = 0; i < 96 && nodeIndex < _nodeCount; i++) {
        final (left, _) = _readNode(nodeIndex);
        nodeIndex = left; // Always take the 0 branch
      }
    }

    // Now traverse the actual IP bits
    final totalBits = isIpv4 ? 32 : 128;
    for (var i = 0; i < totalBits && nodeIndex < _nodeCount; i++) {
      final byteIndex = i ~/ 8;
      final bitPos = 7 - (i % 8);
      final bit = (ipBytes[byteIndex] >> bitPos) & 1;

      final (left, right) = _readNode(nodeIndex);
      nodeIndex = bit == 0 ? left : right;
    }

    // Check if we found data
    if (nodeIndex <= _nodeCount) {
      return null; // No data found
    }

    // Parse the data record
    final dataOffset = (nodeIndex - _nodeCount) + _searchTreeSize;
    final data = _parseDataSection(dataOffset);

    return _extractCityInfo(data);
  }

  (int, int) _readNode(int nodeIndex) {
    final offset = nodeIndex * _nodeByteSize;

    if (_recordSize == 24) {
      final left = (_data[offset] << 16) |
          (_data[offset + 1] << 8) |
          _data[offset + 2];
      final right = (_data[offset + 3] << 16) |
          (_data[offset + 4] << 8) |
          _data[offset + 5];
      return (left, right);
    } else if (_recordSize == 28) {
      final left = ((_data[offset + 3] & 0xF0) << 20) |
          (_data[offset] << 16) |
          (_data[offset + 1] << 8) |
          _data[offset + 2];
      final right = ((_data[offset + 3] & 0x0F) << 24) |
          (_data[offset + 4] << 16) |
          (_data[offset + 5] << 8) |
          _data[offset + 6];
      return (left, right);
    } else {
      final left = (_data[offset] << 24) |
          (_data[offset + 1] << 16) |
          (_data[offset + 2] << 8) |
          _data[offset + 3];
      final right = (_data[offset + 4] << 24) |
          (_data[offset + 5] << 16) |
          (_data[offset + 6] << 8) |
          _data[offset + 7];
      return (left, right);
    }
  }

  dynamic _parseDataSection(int offset) {
    if (offset >= _data.length) return null;
    final (value, _) = _parseValue(offset);
    return value;
  }

  (dynamic, int) _parseValue(int offset) {
    if (offset >= _data.length) return (null, 0);

    final controlByte = _data[offset];
    var type = controlByte >> 5;
    var payloadSize = controlByte & 0x1F;
    var bytesRead = 1;

    if (type == 0) {
      if (offset + 1 >= _data.length) return (null, 0);
      type = _data[offset + 1] + 7;
      bytesRead = 2;
    }

    if (type != 1) {
      if (payloadSize == 29) {
        payloadSize = 29 + _data[offset + bytesRead];
        bytesRead++;
      } else if (payloadSize == 30) {
        payloadSize = 285 +
            (_data[offset + bytesRead] << 8) +
            _data[offset + bytesRead + 1];
        bytesRead += 2;
      } else if (payloadSize == 31) {
        payloadSize = 65821 +
            (_data[offset + bytesRead] << 16) +
            (_data[offset + bytesRead + 1] << 8) +
            _data[offset + bytesRead + 2];
        bytesRead += 3;
      }
    }

    final dataStart = offset + bytesRead;

    switch (type) {
      case 1: // Pointer
        return _parsePointer(offset, controlByte);
      case 2: // UTF-8 String
        final str = utf8.decode(
          _data.sublist(dataStart, dataStart + payloadSize),
          allowMalformed: true,
        );
        return (str, bytesRead + payloadSize);
      case 3: // Double
        if (payloadSize != 8) return (0.0, bytesRead + payloadSize);
        final bytes = ByteData.sublistView(_data, dataStart, dataStart + 8);
        return (bytes.getFloat64(0), bytesRead + 8);
      case 4: // Bytes
        return (_data.sublist(dataStart, dataStart + payloadSize), bytesRead + payloadSize);
      case 5: // Unsigned 16-bit
      case 6: // Unsigned 32-bit
      case 9: // Unsigned 64-bit
      case 10: // Unsigned 128-bit
        return _parseUint(dataStart, payloadSize, bytesRead);
      case 7: // Map
        return _parseMap(dataStart, payloadSize, bytesRead);
      case 8: // Signed 32-bit
        var value = 0;
        for (var i = 0; i < payloadSize; i++) {
          value = (value << 8) | _data[dataStart + i];
        }
        if (payloadSize > 0 && (_data[dataStart] & 0x80) != 0) {
          value -= (1 << (payloadSize * 8));
        }
        return (value, bytesRead + payloadSize);
      case 11: // Array
        return _parseArray(dataStart, payloadSize, bytesRead);
      case 14: // Boolean
        return (payloadSize != 0, bytesRead);
      case 15: // Float
        if (payloadSize != 4) return (0.0, bytesRead + payloadSize);
        final bytes = ByteData.sublistView(_data, dataStart, dataStart + 4);
        return (bytes.getFloat32(0), bytesRead + 4);
      default:
        return (null, bytesRead + payloadSize);
    }
  }

  (dynamic, int) _parsePointer(int offset, int controlByte) {
    final size = (controlByte >> 3) & 0x03;
    final valueBits = controlByte & 0x07;

    int pointer;
    int bytesRead;

    switch (size) {
      case 0:
        pointer = (valueBits << 8) | _data[offset + 1];
        bytesRead = 2;
        break;
      case 1:
        pointer = 2048 +
            ((valueBits << 16) |
            (_data[offset + 1] << 8) |
            _data[offset + 2]);
        bytesRead = 3;
        break;
      case 2:
        pointer = 526336 +
            ((valueBits << 24) |
            (_data[offset + 1] << 16) |
            (_data[offset + 2] << 8) |
            _data[offset + 3]);
        bytesRead = 4;
        break;
      default:
        pointer = (_data[offset + 1] << 24) |
            (_data[offset + 2] << 16) |
            (_data[offset + 3] << 8) |
            _data[offset + 4];
        bytesRead = 5;
    }

    final targetOffset = pointer + _dataSectionStart;
    final (value, _) = _parseValue(targetOffset);
    return (value, bytesRead);
  }

  (int, int) _parseUint(int offset, int size, int headerSize) {
    var value = 0;
    for (var i = 0; i < size; i++) {
      value = (value << 8) | _data[offset + i];
    }
    return (value, headerSize + size);
  }

  (Map<String, dynamic>, int) _parseMap(int offset, int count, int headerSize) {
    final map = <String, dynamic>{};
    var currentOffset = offset;
    var totalBytes = headerSize;

    for (var i = 0; i < count; i++) {
      final (key, keyBytes) = _parseValue(currentOffset);
      currentOffset += keyBytes;
      totalBytes += keyBytes;

      final (value, valueBytes) = _parseValue(currentOffset);
      currentOffset += valueBytes;
      totalBytes += valueBytes;

      if (key is String) {
        map[key] = value;
      }
    }

    return (map, totalBytes);
  }

  (List<dynamic>, int) _parseArray(int offset, int count, int headerSize) {
    final list = <dynamic>[];
    var currentOffset = offset;
    var totalBytes = headerSize;

    for (var i = 0; i < count; i++) {
      final (value, bytes) = _parseValue(currentOffset);
      currentOffset += bytes;
      totalBytes += bytes;
      list.add(value);
    }

    return (list, totalBytes);
  }

  /// Extract city info from parsed data record.
  CityLookupResult? _extractCityInfo(dynamic data) {
    if (data is! Map) return null;

    // Extract city name (prefer English)
    String? cityName;
    if (data['city'] is Map) {
      final names = data['city']['names'];
      if (names is Map) {
        cityName = names['en'] as String? ?? names.values.firstOrNull as String?;
      }
    }

    // Extract country code
    String? countryCode;
    if (data['country'] is Map) {
      countryCode = data['country']['iso_code'] as String?;
    }
    countryCode ??= (data['registered_country'] is Map)
        ? data['registered_country']['iso_code'] as String?
        : null;

    // Extract coordinates
    double? lat, lon;
    if (data['location'] is Map) {
      lat = (data['location']['latitude'] as num?)?.toDouble();
      lon = (data['location']['longitude'] as num?)?.toDouble();
    }

    // Must have at least country and coordinates
    if (countryCode == null || lat == null || lon == null) {
      return null;
    }

    return CityLookupResult(
      city: cityName ?? 'Unknown',
      country: countryCode,
      lat: lat,
      lon: lon,
    );
  }
}

/// Simple LRU cache implementation.
class _LruCache<K, V> {
  final int maxSize;
  final _map = <K, V>{};
  final _accessOrder = <K>[];

  int _hits = 0;
  int _misses = 0;

  _LruCache({required this.maxSize});

  int get length => _map.length;

  double get hitRate {
    final total = _hits + _misses;
    return total > 0 ? _hits / total : 0.0;
  }

  bool containsKey(K key) {
    final found = _map.containsKey(key);
    if (found) {
      _hits++;
      _touchKey(key);
    } else {
      _misses++;
    }
    return found;
  }

  V? get(K key) {
    _touchKey(key);
    return _map[key];
  }

  void put(K key, V value) {
    if (_map.containsKey(key)) {
      _map[key] = value;
      _touchKey(key);
      return;
    }

    // Evict oldest if at capacity
    while (_map.length >= maxSize && _accessOrder.isNotEmpty) {
      final oldest = _accessOrder.removeAt(0);
      _map.remove(oldest);
    }

    _map[key] = value;
    _accessOrder.add(key);
  }

  void _touchKey(K key) {
    _accessOrder.remove(key);
    _accessOrder.add(key);
  }

  void clear() {
    _map.clear();
    _accessOrder.clear();
    _hits = 0;
    _misses = 0;
  }
}
