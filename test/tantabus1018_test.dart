import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1018 guest probe proves public listing, no key', () {
    expect(philomenaProbeQuery(filterId: 2, guest: true), {
      'per_page': '1',
      'q': '*',
      'filter_id': '2',
    });
    expect(philomenaProbeQuery(key: 'k', filterId: 2), {
      'per_page': '1',
      'q': 'my:faves',
      'key': 'k',
      'filter_id': '2',
    });
    expect(philomenaProbeQuery()['q'], '*');
  });

  test('§1018 only refusal statuses retry guest', () {
    for (final int status in [400, 401, 403]) {
      expect(philomenaGuestRetryOnError(status), isTrue, reason: '$status');
    }
    // §1366: 501 anti-bot is IP-based; guest retry only
    // doubles the pressure.
    for (final int? status in [null, 404, 429, 500, 501, 503]) {
      expect(philomenaGuestRetryOnError(status), isFalse, reason: '$status');
    }
  });

  test('§1018 tantabus filter and philomena family kept', () {
    expect(philomenaFilterIdForHost('https://tantabus.ai'), 2);
    expect(isPhilomenaHost('https://tantabus.ai'), isTrue);
    expect(isAiSourceHost('https://tantabus.ai'), isTrue);
  });
}
