import 'dart:io';
import 'package:postgres/postgres.dart';

void main() async {
  final dbUrl = Platform.environment['DATABASE_URL'] ?? 'postgres://postgres@localhost:5432/yaimbo_portal';

  final uri = Uri.parse(dbUrl);
  final conn = await Connection.open(
    Endpoint(
      host: uri.host,
      port: uri.port,
      database: uri.pathSegments.first,
      username: uri.userInfo.split(':').first,
      password: uri.userInfo.contains(':') ? uri.userInfo.split(':').last : null,
    ),
    settings: ConnectionSettings(sslMode: SslMode.disable),
  );

  // First get the verification token
  final selectResult = await conn.execute(
    Sql.named("SELECT id, email, verification_token FROM customers WHERE email = @email"),
    parameters: {"email": "stripe-test@example.com"},
  );

  if (selectResult.isEmpty) {
    print("User not found");
    await conn.close();
    return;
  }

  print("Found user: ${selectResult.first}");

  // Verify the user
  final result = await conn.execute(
    Sql.named("UPDATE customers SET email_verified = true, verification_token = null WHERE email = @email"),
    parameters: {"email": "stripe-test@example.com"},
  );
  print("Verified user. Updated ${result.affectedRows} rows");
  await conn.close();
}
