import 'dart:io';

import 'package:e1547/shared/data/itaku.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1324 enmienda log (Okami 2026-12-31 18:56 CST, PC
/// build §1310–§1321): Home/Hot maturity incl. NSFW pero
/// nsfw=0 en todas las páginas (Hot aún -num_likes, build
/// vieja §1322), like Dio 401 y oculta unconfirmed
/// seeded=2 storage=1 con runner ok en ~3 s. Confirma
/// Bearer guardado rechazado: feed sobrevive guest-retry
/// capado y el like muere con ese mismo token.
void main() {
  test('§1324 log: cookie-only retry cubre Dio y oculta', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    // Detail y toggle Dio reintentan cookie-only tras
    // 401/403 (nunca togglearon), sin borrar sesión.
    expect(client, contains('cookieOnlyRetry'));
    expect(client, contains('e.status != 401 && e.status != 403'));
    final String s = itakuLikeHiddenScript(postId: 7, like: true);
    expect(s, contains('detailInit(false)'));
    expect(s, contains('likeInit(false)'));
  });

  test('§1324 log: unconfirmed ahora nombra status', () {
    expect(
      itakuLikeHiddenStatus('{"outcome":"unconfirmed","status":401}'),
      401,
    );
    expect(itakuLikeHiddenOutcome('{"outcome":"unconfirmed","status":401}'),
        'unconfirmed');
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('status=\${itakuLikeHiddenStatus(envelope)}'));
  });
}
