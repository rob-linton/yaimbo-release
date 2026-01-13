import 'dart:convert';

import 'package:redis/redis.dart';

class RedisService {
  final String connectionUrl;
  RedisConnection? _connection;
  Command? _command;

  RedisService(this.connectionUrl);

  bool get isConnected => _command != null;

  Future<void> connect() async {
    final uri = Uri.parse(connectionUrl);
    final host = uri.host.isEmpty ? 'localhost' : uri.host;
    final port = uri.port == 0 ? 6379 : uri.port;

    _connection = RedisConnection();
    _command = await _connection!.connect(host, port);

    // Handle password if present
    if (uri.userInfo.isNotEmpty) {
      final parts = uri.userInfo.split(':');
      final password = parts.length > 1 ? parts[1] : parts[0];
      await _command!.send_object(['AUTH', password]);
    }
  }

  Future<void> close() async {
    await _connection?.close();
    _connection = null;
    _command = null;
  }

  Future<dynamic> _send(List<dynamic> command) async {
    if (_command == null) {
      throw StateError('Redis not connected');
    }
    return await _command!.send_object(command);
  }

  // String operations
  Future<String?> get(String key) async {
    final result = await _send(['GET', key]);
    return result as String?;
  }

  /// Batch get multiple keys in a single round-trip (MGET)
  Future<List<String?>> mget(List<String> keys) async {
    if (keys.isEmpty) return [];
    final result = await _send(['MGET', ...keys]);
    if (result == null) return List.filled(keys.length, null);
    return (result as List).map((e) => e as String?).toList();
  }

  Future<void> set(String key, String value, {int? expireSeconds}) async {
    if (expireSeconds != null) {
      await _send(['SET', key, value, 'EX', expireSeconds]);
    } else {
      await _send(['SET', key, value]);
    }
  }

  Future<bool> exists(String key) async {
    final result = await _send(['EXISTS', key]);
    return result == 1;
  }

  Future<void> del(String key) async {
    await _send(['DEL', key]);
  }

  /// Atomically rename a key. Overwrites destination if it exists.
  Future<void> rename(String key, String newKey) async {
    await _send(['RENAME', key, newKey]);
  }

  Future<void> delMultiple(List<String> keys) async {
    if (keys.isEmpty) return;
    await _send(['DEL', ...keys]);
  }

  // Hash operations
  Future<Map<String, String>> hgetall(String key) async {
    final result = await _send(['HGETALL', key]);
    if (result == null) return {};
    final list = result as List;
    final map = <String, String>{};
    for (var i = 0; i < list.length; i += 2) {
      map[list[i] as String] = list[i + 1] as String;
    }
    return map;
  }

  Future<String?> hget(String key, String field) async {
    final result = await _send(['HGET', key, field]);
    return result as String?;
  }

  Future<void> hset(String key, String field, String value) async {
    await _send(['HSET', key, field, value]);
  }

  Future<void> hmset(String key, Map<String, String> fields) async {
    if (fields.isEmpty) return;
    final args = <dynamic>['HMSET', key];
    fields.forEach((k, v) {
      args.add(k);
      args.add(v);
    });
    await _send(args);
  }

  Future<void> hdel(String key, String field) async {
    await _send(['HDEL', key, field]);
  }

  Future<bool> hexists(String key, String field) async {
    final result = await _send(['HEXISTS', key, field]);
    return result == 1;
  }

  // Set operations
  Future<Set<String>> smembers(String key) async {
    final result = await _send(['SMEMBERS', key]);
    if (result == null) return {};
    return (result as List).map((e) => e as String).toSet();
  }

  Future<void> sadd(String key, String value) async {
    await _send(['SADD', key, value]);
  }

  Future<void> srem(String key, String value) async {
    await _send(['SREM', key, value]);
  }

  Future<bool> sismember(String key, String value) async {
    final result = await _send(['SISMEMBER', key, value]);
    return result == 1;
  }

  /// Get the number of members in a set (SCARD)
  Future<int> scard(String key) async {
    final result = await _send(['SCARD', key]);
    return result as int? ?? 0;
  }

  /// Get the number of fields in a hash (HLEN)
  Future<int> hlen(String key) async {
    final result = await _send(['HLEN', key]);
    return result as int? ?? 0;
  }

  // List operations
  Future<List<String>> lrange(String key, int start, int stop) async {
    final result = await _send(['LRANGE', key, start, stop]);
    if (result == null) return [];
    return (result as List).map((e) => e as String).toList();
  }

  Future<void> lpush(String key, String value) async {
    await _send(['LPUSH', key, value]);
  }

  Future<void> rpush(String key, String value) async {
    await _send(['RPUSH', key, value]);
  }

  Future<void> ltrim(String key, int start, int stop) async {
    await _send(['LTRIM', key, start, stop]);
  }

  /// Remove elements from a list (LREM)
  /// count > 0: Remove first count occurrences
  /// count < 0: Remove last abs(count) occurrences
  /// count = 0: Remove all occurrences
  Future<int> lrem(String key, int count, String value) async {
    final result = await _send(['LREM', key, count, value]);
    return result as int? ?? 0;
  }

  // Sorted set operations
  Future<void> zadd(String key, double score, String member) async {
    // Redis expects score as string representation
    await _send(['ZADD', key, score.toString(), member]);
  }

  Future<List<String>> zrangebyscore(
    String key,
    String min,
    String max, {
    int? offset,
    int? count,
  }) async {
    final args = <dynamic>['ZRANGEBYSCORE', key, min, max];
    if (offset != null && count != null) {
      args.addAll(['LIMIT', offset, count]);
    }
    final result = await _send(args);
    if (result == null) return [];
    return (result as List).map((e) => e as String).toList();
  }

  Future<void> zremrangebyscore(String key, String min, String max) async {
    await _send(['ZREMRANGEBYSCORE', key, min, max]);
  }

  /// Get top N members from sorted set in descending order with scores
  /// Returns list of (member, score) pairs
  Future<List<(String, double)>> zrevrangeWithScores(String key, int start, int stop) async {
    final result = await _send(['ZREVRANGE', key, start, stop, 'WITHSCORES']);
    if (result == null) return [];
    final list = result as List;
    final pairs = <(String, double)>[];
    for (var i = 0; i < list.length; i += 2) {
      final member = list[i] as String;
      final score = double.tryParse(list[i + 1] as String) ?? 0.0;
      pairs.add((member, score));
    }
    return pairs;
  }

  /// Get the score of a member in a sorted set
  Future<double?> zscore(String key, String member) async {
    final result = await _send(['ZSCORE', key, member]);
    if (result == null) return null;
    return double.tryParse(result as String);
  }

  /// Get the number of members in a sorted set
  Future<int> zcard(String key) async {
    final result = await _send(['ZCARD', key]);
    return result as int? ?? 0;
  }

  // Key scanning
  Future<List<String>> scan(String pattern, {int count = 100}) async {
    final keys = <String>[];
    var cursor = '0';
    do {
      final result = await _send(['SCAN', cursor, 'MATCH', pattern, 'COUNT', count]);
      final list = result as List;
      cursor = list[0] as String;
      final batch = (list[1] as List).map((e) => e as String);
      keys.addAll(batch);
    } while (cursor != '0');
    return keys;
  }

  // Increment operations
  Future<int> incr(String key) async {
    final result = await _send(['INCR', key]);
    return result as int;
  }

  Future<int> incrby(String key, int increment) async {
    final result = await _send(['INCRBY', key, increment]);
    return result as int;
  }

  Future<int> hincrby(String key, String field, int increment) async {
    final result = await _send(['HINCRBY', key, field, increment]);
    return result as int;
  }

  // TTL operations
  Future<void> expire(String key, int seconds) async {
    await _send(['EXPIRE', key, seconds]);
  }

  Future<int> ttl(String key) async {
    final result = await _send(['TTL', key]);
    return result as int;
  }

  // Pub/Sub
  Future<void> publish(String channel, String message) async {
    await _send(['PUBLISH', channel, message]);
  }

  // Type detection
  Future<String> type(String key) async {
    final result = await _send(['TYPE', key]);
    return result as String;
  }

  // JSON helpers
  Future<Map<String, dynamic>?> getJson(String key) async {
    final value = await get(key);
    if (value == null) return null;
    return jsonDecode(value) as Map<String, dynamic>;
  }

  Future<void> setJson(String key, Map<String, dynamic> value, {int? expireSeconds}) async {
    await set(key, jsonEncode(value), expireSeconds: expireSeconds);
  }

  Future<List<Map<String, dynamic>>?> getJsonList(String key) async {
    final value = await get(key);
    if (value == null) return null;
    final list = jsonDecode(value) as List;
    return list.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<void> setJsonList(String key, List<Map<String, dynamic>> value) async {
    await set(key, jsonEncode(value));
  }

  // Raw command execution (for admin use)
  Future<dynamic> rawCommand(List<String> args) async {
    return await _send(args);
  }
}
