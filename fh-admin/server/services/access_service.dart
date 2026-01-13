import '../redis_service.dart';

/// Represents a user authorized to access this instance
class AccessUser {
  final String customerId;
  final String email;
  final int addedAt;
  final String addedBy;

  AccessUser({
    required this.customerId,
    required this.email,
    required this.addedAt,
    required this.addedBy,
  });

  Map<String, dynamic> toJson() => {
        'customer_id': customerId,
        'email': email,
        'added_at': addedAt,
        'added_by': addedBy,
      };
}

/// Service for managing the instance access list
///
/// Controls which portal users are authorized to access this instance
/// as super-admin. The first user is added during setup, and any
/// authorized user can add/remove others.
class AccessService {
  final RedisService redisService;

  /// Redis keys
  static const String _keyAccessUsers = 'fh:access:users';
  static const String _keyAccessUserPrefix = 'fh:access:user:';

  AccessService({required this.redisService});

  /// Check if a customer is authorized to access this instance
  Future<bool> isAuthorized(String customerId) async {
    return await redisService.sismember(_keyAccessUsers, customerId);
  }

  /// Check if the access list exists (has any users)
  Future<bool> hasAccessList() async {
    final count = await redisService.scard(_keyAccessUsers);
    return count > 0;
  }

  /// Get the count of authorized users
  Future<int> getUserCount() async {
    return await redisService.scard(_keyAccessUsers);
  }

  /// Get all authorized users
  Future<List<AccessUser>> getAuthorizedUsers() async {
    final customerIds = await redisService.smembers(_keyAccessUsers);
    final users = <AccessUser>[];

    for (final customerId in customerIds) {
      final userData = await redisService.hgetall('$_keyAccessUserPrefix$customerId');
      if (userData.isNotEmpty) {
        users.add(AccessUser(
          customerId: customerId,
          email: userData['email'] ?? '',
          addedAt: int.tryParse(userData['added_at'] ?? '') ?? 0,
          addedBy: userData['added_by'] ?? '',
        ));
      }
    }

    // Sort by added_at (oldest first)
    users.sort((a, b) => a.addedAt.compareTo(b.addedAt));
    return users;
  }

  /// Add a user to the access list
  ///
  /// [customerId] - The portal customer ID (UUID)
  /// [email] - The user's email address
  /// [addedBy] - Who added this user ('__setup__' for initial user, or email of admin)
  Future<void> addUser(String customerId, String email, String addedBy) async {
    // Add to the set
    await redisService.sadd(_keyAccessUsers, customerId);

    // Store user metadata
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await redisService.hmset('$_keyAccessUserPrefix$customerId', {
      'email': email,
      'added_at': now.toString(),
      'added_by': addedBy,
    });
  }

  /// Remove a user from the access list
  ///
  /// Returns false if this would leave zero users (lockout prevention)
  Future<bool> removeUser(String customerId) async {
    // Check current count
    final count = await redisService.scard(_keyAccessUsers);
    if (count <= 1) {
      // Don't allow removing the last user
      return false;
    }

    // Remove from set
    await redisService.srem(_keyAccessUsers, customerId);

    // Remove metadata
    await redisService.del('$_keyAccessUserPrefix$customerId');

    return true;
  }

  /// Update email for an existing user (in case it changed on portal)
  Future<void> updateUserEmail(String customerId, String email) async {
    final exists = await redisService.sismember(_keyAccessUsers, customerId);
    if (exists) {
      await redisService.hset('$_keyAccessUserPrefix$customerId', 'email', email);
    }
  }

  /// Migrate existing instance to access list
  ///
  /// If no access list exists but we have a linked account (fh:account:customer_id),
  /// automatically add that customer to the access list.
  Future<bool> migrateIfNeeded() async {
    // Check if access list already exists
    if (await hasAccessList()) {
      return false; // Already migrated
    }

    // Check for existing linked account
    final customerId = await redisService.get('fh:account:customer_id');
    final email = await redisService.get('fh:account:email');

    if (customerId != null && customerId.isNotEmpty) {
      // Migrate the existing user
      await addUser(customerId, email ?? '', '__migration__');
      return true;
    }

    return false;
  }
}
