import 'dart:convert';
import 'dart:typed_data';

/// Represents a parsed IP range entry from an MMDB database.
class MmdbEntry {
  final BigInt startIp;
  final BigInt endIp;
  final String code;
  final int version; // 4 or 6

  MmdbEntry({
    required this.startIp,
    required this.endIp,
    required this.code,
    required this.version,
  });

  @override
  String toString() => 'MmdbEntry($startIp-$endIp: $code, v$version)';
}

/// Pure Dart parser for MaxMind MMDB files.
///
/// This parser iterates over all IP ranges in the database, extracting
/// country codes or ASN numbers. It implements the MMDB spec from:
/// https://maxmind.github.io/MaxMind-DB/
///
/// Usage:
/// ```dart
/// final bytes = await File('GeoLite2-Country.mmdb').readAsBytes();
/// final parser = MmdbParser(bytes);
/// await for (final entry in parser.iterateEntries('country')) {
///   print('${entry.startIp}-${entry.endIp}: ${entry.code}');
/// }
/// ```
class MmdbParser {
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

  /// Enable debug logging
  static bool debug = true;

  MmdbParser(this._data) {
    _parseMetadata();
    if (debug) {
      // ignore: avoid_print
      print('[MMDB] Parsed metadata: nodeCount=$_nodeCount, recordSize=$_recordSize, ipVersion=$_ipVersion');
      // ignore: avoid_print
      print('[MMDB] searchTreeSize=$_searchTreeSize, dataSectionStart=$_dataSectionStart');
    }
  }

  /// Find and parse the metadata section at the end of the file.
  void _parseMetadata() {
    // Search backwards for the metadata marker
    final markerStart = _findMetadataMarker();
    if (markerStart == -1) {
      throw FormatException('MMDB metadata marker not found');
    }

    // Parse metadata as a map starting after the marker
    final metadataOffset = markerStart + _metadataMarker.length;
    final metadata = _parseDataSection(metadataOffset);

    if (metadata is! Map) {
      throw FormatException('MMDB metadata is not a map');
    }

    // Extract required fields
    _nodeCount = metadata['node_count'] as int? ?? 0;
    _recordSize = metadata['record_size'] as int? ?? 0;
    _ipVersion = metadata['ip_version'] as int? ?? 4;

    if (_recordSize != 24 && _recordSize != 28 && _recordSize != 32) {
      throw FormatException('Unsupported record size: $_recordSize');
    }

    // Calculate derived values
    _nodeByteSize = (_recordSize * 2) ~/ 8;
    _searchTreeSize = _nodeCount * _nodeByteSize;
    _dataSectionStart = _searchTreeSize + 16; // 16 bytes of NULLs separator
  }

  /// Find the last occurrence of the metadata marker.
  int _findMetadataMarker() {
    // Search backwards from the end (more efficient for large files)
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

  /// Iterate all entries in the database.
  ///
  /// [dbType] should be 'country' or 'asn' to extract the appropriate field.
  Stream<MmdbEntry> iterateEntries(String dbType) async* {
    // Traverse the entire tree using depth-first search
    // We track the current bit prefix to compute IP ranges
    final stack = <_TraversalState>[];

    // Start at node 0
    // For IPv4-only databases, start from node 0
    // For IPv6 databases with IPv4 data, we traverse the whole tree
    stack.add(_TraversalState(nodeIndex: 0, depth: 0, prefix: BigInt.zero));

    final maxDepth = _ipVersion == 6 ? 128 : 32;
    int entriesYielded = 0;
    int nodesVisited = 0;

    // ignore: avoid_print
    if (debug) print('[MMDB] Starting iteration for $dbType, maxDepth=$maxDepth');

    while (stack.isNotEmpty) {
      final state = stack.removeLast();
      nodesVisited++;

      // Yield to event loop periodically to allow progress polling and other requests
      // Every 10,000 nodes, give the event loop a chance to process other tasks
      if (nodesVisited % 10000 == 0) {
        await Future.delayed(Duration.zero);
      }

      if (nodesVisited % 100000 == 0 && debug) {
        // ignore: avoid_print
        print('[MMDB] Progress: $nodesVisited nodes visited, $entriesYielded entries yielded, stack size=${stack.length}');
      }

      if (state.depth >= maxDepth) {
        // Reached maximum depth, shouldn't happen in valid data
        continue;
      }

      // Read the node's two records
      final (leftRecord, rightRecord) = _readNode(state.nodeIndex);

      // Process right child first (so left is processed first due to stack)
      for (final (record, bit) in [(rightRecord, 1), (leftRecord, 0)]) {
        final newPrefix = (state.prefix << 1) | BigInt.from(bit);
        final newDepth = state.depth + 1;

        if (record < _nodeCount) {
          // This is a pointer to another node - continue traversal
          stack.add(_TraversalState(
            nodeIndex: record,
            depth: newDepth,
            prefix: newPrefix,
          ));
        } else if (record > _nodeCount) {
          // This is a data pointer - extract the entry
          final dataOffset = (record - _nodeCount) + _searchTreeSize;
          final data = _parseDataSection(dataOffset);

          if (data == null) continue;

          // Extract code based on database type
          String? code;
          if (dbType == 'country') {
            code = _extractCountryCode(data);
          } else if (dbType == 'asn') {
            code = _extractAsn(data);
          }

          if (code == null) continue;

          // Calculate IP range from prefix
          final (startIp, endIp, version) = _prefixToRange(newPrefix, newDepth, maxDepth);

          entriesYielded++;
          if (entriesYielded <= 5 && debug) {
            // ignore: avoid_print
            print('[MMDB] Entry $entriesYielded: $code (v$version) $startIp-$endIp');
          }

          yield MmdbEntry(
            startIp: startIp,
            endIp: endIp,
            code: code,
            version: version,
          );
        }
        // record == _nodeCount means no data, skip
      }
    }

    if (debug) {
      // ignore: avoid_print
      print('[MMDB] Iteration complete: $nodesVisited nodes visited, $entriesYielded entries yielded');
    }
  }

  /// Read left and right records from a node.
  (int, int) _readNode(int nodeIndex) {
    final offset = nodeIndex * _nodeByteSize;

    if (_recordSize == 24) {
      // 6 bytes: 3 bytes left, 3 bytes right
      final left = (_data[offset] << 16) |
          (_data[offset + 1] << 8) |
          _data[offset + 2];
      final right = (_data[offset + 3] << 16) |
          (_data[offset + 4] << 8) |
          _data[offset + 5];
      return (left, right);
    } else if (_recordSize == 28) {
      // 7 bytes total: two 28-bit (3.5 byte) records
      // Per MMDB spec: middle byte's high 4 bits are the high bits of the
      // left record, and the low 4 bits are the high bits of the right record.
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
      // 32-bit: 8 bytes, 4 bytes each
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

  /// Parse a value from the data section.
  dynamic _parseDataSection(int offset) {
    if (offset >= _data.length) return null;

    final (value, _) = _parseValue(offset);
    return value;
  }

  /// Parse a single value and return (value, bytes consumed).
  (dynamic, int) _parseValue(int offset) {
    if (offset >= _data.length) return (null, 0);

    final controlByte = _data[offset];
    var type = controlByte >> 5; // Top 3 bits
    var payloadSize = controlByte & 0x1F; // Bottom 5 bits

    var bytesRead = 1;

    // Extended type (type 0 means extended)
    if (type == 0) {
      if (offset + 1 >= _data.length) return (null, 0);
      type = _data[offset + 1] + 7;
      bytesRead = 2;
    }

    // Handle payload size for non-pointer types
    if (type != 1) {
      // Type 1 is pointer, handled separately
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
        return (
          _data.sublist(dataStart, dataStart + payloadSize),
          bytesRead + payloadSize
        );

      case 5: // Unsigned 16-bit integer
      case 6: // Unsigned 32-bit integer
      case 9: // Unsigned 64-bit integer
      case 10: // Unsigned 128-bit integer
        return _parseUint(dataStart, payloadSize, bytesRead);

      case 7: // Map
        return _parseMap(dataStart, payloadSize, bytesRead);

      case 8: // Signed 32-bit integer
        var value = 0;
        for (var i = 0; i < payloadSize; i++) {
          value = (value << 8) | _data[dataStart + i];
        }
        // Sign extend if needed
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
        // Unknown type, skip
        return (null, bytesRead + payloadSize);
    }
  }

  /// Parse a pointer value.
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
        // Parentheses required: + has higher precedence than |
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

    // Resolve the pointer
    final targetOffset = pointer + _dataSectionStart;
    final (value, _) = _parseValue(targetOffset);
    return (value, bytesRead);
  }

  /// Parse an unsigned integer.
  (int, int) _parseUint(int offset, int size, int headerSize) {
    var value = 0;
    for (var i = 0; i < size; i++) {
      value = (value << 8) | _data[offset + i];
    }
    return (value, headerSize + size);
  }

  /// Parse a map.
  (Map<String, dynamic>, int) _parseMap(int offset, int count, int headerSize) {
    final map = <String, dynamic>{};
    var currentOffset = offset;
    var totalBytes = headerSize;

    for (var i = 0; i < count; i++) {
      // Parse key (should be a string)
      final (key, keyBytes) = _parseValue(currentOffset);
      currentOffset += keyBytes;
      totalBytes += keyBytes;

      // Parse value
      final (value, valueBytes) = _parseValue(currentOffset);
      currentOffset += valueBytes;
      totalBytes += valueBytes;

      if (key is String) {
        map[key] = value;
      }
    }

    return (map, totalBytes);
  }

  /// Parse an array.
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

  /// Extract country code from data record.
  String? _extractCountryCode(dynamic data) {
    if (data is! Map) return null;

    // Try country.iso_code first
    if (data['country'] is Map) {
      final code = data['country']['iso_code'];
      if (code is String && code.isNotEmpty) return code;
    }

    // Fall back to registered_country.iso_code
    if (data['registered_country'] is Map) {
      final code = data['registered_country']['iso_code'];
      if (code is String && code.isNotEmpty) return code;
    }

    return null;
  }

  /// Extract ASN from data record.
  String? _extractAsn(dynamic data) {
    if (data is! Map) return null;

    final asn = data['autonomous_system_number'];
    if (asn is int) {
      return 'AS$asn';
    }

    return null;
  }

  /// Convert a bit prefix to an IP range.
  (BigInt, BigInt, int) _prefixToRange(BigInt prefix, int prefixLen, int maxDepth) {
    // Determine if this is IPv4 or IPv6
    // For IPv6 databases, IPv4 addresses are mapped to ::ffff:0:0/96
    int version;
    BigInt startIp, endIp;

    if (maxDepth == 128) {
      // IPv6 database
      if (prefixLen <= 96) {
        // Could be IPv4-mapped, but treat as IPv6 for now
        version = 6;
      } else {
        // Check if it's in the IPv4-mapped range (::ffff:0:0/96)
        // The first 96 bits are: 80 zero bits + 16 one bits (0xFFFF)
        // As a numeric value, that's just 0xFFFF = 65535
        final ipv4MappedPrefix = BigInt.from(0xFFFF);
        final top96Bits = prefix >> (prefixLen - 96);

        if (prefixLen > 96 && top96Bits == ipv4MappedPrefix) {
          // This is an IPv4-mapped address
          version = 4;
          final ipv4Bits = prefixLen - 96;
          final ipv4Prefix = prefix & ((BigInt.one << ipv4Bits) - BigInt.one);
          startIp = ipv4Prefix << (32 - ipv4Bits);
          endIp = startIp + (BigInt.one << (32 - ipv4Bits)) - BigInt.one;
          return (startIp, endIp, version);
        } else {
          version = 6;
        }
      }

      // Regular IPv6
      startIp = prefix << (128 - prefixLen);
      endIp = startIp + (BigInt.one << (128 - prefixLen)) - BigInt.one;
    } else {
      // IPv4 database
      version = 4;
      startIp = prefix << (32 - prefixLen);
      endIp = startIp + (BigInt.one << (32 - prefixLen)) - BigInt.one;
    }

    return (startIp, endIp, version);
  }
}

/// Internal class to track tree traversal state.
class _TraversalState {
  final int nodeIndex;
  final int depth;
  final BigInt prefix;

  _TraversalState({
    required this.nodeIndex,
    required this.depth,
    required this.prefix,
  });
}
