import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('redactSecrets strips tokens, secrets and cookies', () {
    const String error =
        'SqliteException(2067): INSERT INTO identities_table '
        'VALUES (1, sofurry.com, user, {"x-sofurry-access-token":'
        '"abc123", "client_secret":"shh", "cookie":"PHPSESSID=xyz"}) '
        'Authorization: Bearer tok123 access_token=zzz';
    final String redacted = redactSecrets(error);
    expect(redacted, isNot(contains('abc123')));
    expect(redacted, isNot(contains('shh')));
    expect(redacted, isNot(contains('xyz')));
    expect(redacted, isNot(contains('tok123')));
    expect(redacted, isNot(contains('zzz')));
    expect(redacted, contains('<redacted>'));
  });
}
