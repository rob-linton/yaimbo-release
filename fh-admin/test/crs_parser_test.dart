import 'package:flutter_test/flutter_test.dart';

import '../server/crs_parser.dart';

Map<String, dynamic> only(List<ParsedRule> rules) => rules.single.toJson();

void main() {
  List<ParsedRule> parse(String conf) => CrsParser().parseFiles({'test.conf': conf});

  test('keeps every transformation in order, and t:none clears', () {
    final rule = only(parse(
        r'''SecRule ARGS "@rx x" "id:1,phase:2,block,t:lowercase,t:none,t:urlDecodeUni,t:htmlEntityDecode,severity:'CRITICAL'"'''));
    expect(rule['transformations'], ['urlDecodeUni', 'htmlEntityDecode']);
    expect(rule['score_delta'], 5);
  });

  test('block scores, deny refuses', () {
    final rules = parse('''
SecRule ARGS "@rx x" "id:1,phase:2,block,severity:'CRITICAL'"
SecRule ARGS "@rx x" "id:2,phase:2,deny,severity:'CRITICAL'"
''');
    expect(rules.map((r) => r.action), ['block', 'deny']);
  });

  test('links a chain of any length and leaves the next rule alone', () {
    final rules = parse('''
SecRule REQUEST_METHOD "@streq GET" "id:1,phase:1,block,severity:'CRITICAL',chain"
  SecRule REQUEST_HEADERS:A "@rx a" "chain"
  SecRule REQUEST_HEADERS:B "@rx b" "t:none,setvar:'tx.x=1'"
SecRule ARGS "@rx c" "id:2,phase:2,pass"
''');
    expect(rules.map((r) => r.id), ['1', '2']);
    expect(rules.first.action, 'block');
    expect(rules.first.chainNext!.chainNext!.operatorValue, 'b');
    expect(rules.last.chainNext, isNull);
  });

  test('drops a whole chain when one link cannot be evaluated', () {
    final rules = parse('''
SecRule REQUEST_METHOD "@rx ^(.*)" "id:1,phase:1,block,capture,chain"
  SecRule TX:1 "@rx a" "t:none"
SecRule REQUEST_METHOD "!@within %{tx.allowed_methods}" "id:2,phase:1,block"
SecRule ARGS "@pmFromFile missing.data" "id:3,phase:2,block"
SecRule ARGS "@rx ok" "id:4,phase:2,block"
''');
    expect(rules.map((r) => r.id), ['4']);
  });

  test('keeps exclusions and counts as the proxy expects them', () {
    final rule = only(parse(
        'SecRule REQUEST_COOKIES|!REQUEST_COOKIES:/__utm/|&ARGS "@rx x" "id:1,phase:2,block"'));
    expect(rule['variables'], [
      {'name': 'REQUEST_COOKIES'},
      {'name': 'REQUEST_COOKIES', 'negated': true, 'regex_selector': '__utm'},
      {'name': '&ARGS'},
    ]);
  });
}
