/// Hash an IP address the way fh-client does (`hash_ip` in waf/trust.rs).
/// Trust profiles are stored under this hash, so both sides have to agree.
String trustIpHash(String ip) {
  var hash = 0;
  for (final unit in ip.codeUnits) {
    hash = ((hash << 5) - hash) + unit; // Dart ints wrap at 64 bits, like i64
  }
  return hash.abs().toRadixString(16);
}
