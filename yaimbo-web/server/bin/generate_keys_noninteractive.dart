/// Non-interactive key generator for automated setup
import '../services/crypto_service.dart';

Future<void> main() async {
  final cryptoService = CryptoService();
  final keypair = await cryptoService.generateKeypair();

  // Output in a parseable format
  print('YAIMBO_LICENSE_PRIVATE_KEY=${keypair['privateKey']}');
  print('YAIMBO_LICENSE_PUBLIC_KEY=${keypair['publicKey']}');
}
