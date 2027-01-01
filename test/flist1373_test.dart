import 'dart:io';

import 'package:e1547/post/data/flist_gallery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1373 gate arms once, Retry-After clamped, then releases', () {
    final FListProfileGate gate = FListProfileGate();
    final DateTime t = DateTime(2027);
    expect(gate.isRateLimited(now: t), isFalse);
    expect(
      gate.noteRateLimited(retryAfter: const Duration(seconds: 2), now: t),
      isTrue,
    );
    // Clamped up to 30 s.
    expect(gate.isRateLimited(now: t.add(const Duration(seconds: 29))), isTrue);
    expect(gate.noteRateLimited(now: t), isFalse);
    expect(gate.isRateLimited(now: t.add(const Duration(minutes: 6))), isFalse);
    expect(fListRetryAfter('45'), const Duration(seconds: 45));
    expect(fListRetryAfter('x'), isNull);
    expect(fListRetryAfter(null), isNull);
  });

  test('§1373 client: gate, wave of 3, futures captured, no map !', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('fListProfileGate.noteRateLimited'));
    expect(client, contains('if (fListProfileGate.rateLimited) return;'));
    expect(client, contains('_fListVerifyChunkProfiles = 3;'));
    expect(client, contains('final List<Future<void>> wanted = ['));
    expect(client, isNot(contains('_fListKinkProfileLoads[profile]!')));
    expect(client, isNot(contains('_fListKinkTagsCache[url]!')));
    expect(client, contains("'outcome': 'rate-limited-backoff'"));
  });

  test('§1373 hidden WebView pending completer is not recursive', () {
    final String web = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    expect(
      web,
      contains(
        'static Completer<String> _newPending() {\n'
        '    // §1373: this called itself',
      ),
    );
    expect(
      web,
      contains(
        'final Completer<String> pending = '
        'Completer<String>();',
      ),
    );
    expect(web, contains('pending.future.ignore();'));
    expect(web, contains('waiter.future.ignore();'));
  });
}
