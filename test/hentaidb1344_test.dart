import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1344 (Okami 2026-12-31 20:45 CST, PC build
/// §1322–§1343 log, seguimiento mañana): Parodies
/// still empty — categories tags=1131 parodies=0,
/// enrich-hidden ok paths=60 rows=0, hidden leg
/// 10–30 ms on every reused window, api-hidden
/// error status=null in 12–19 ms, while the fresh
/// window answered ok in 4435 ms. The reused-window
/// leg launched the standing URL, _waitForUrl
/// returned on the old document's identical URL,
/// readiness passed there, and the committing
/// reload destroyed the script's fetch context:
/// every fetch aborted and rows came back empty.
void main() {
  test('§1344 nav stamp distinguishes old from committed document', () {
    expect(hiddenNavStampJs('123'), contains("__fluffyNavStamp = '123'"));
    expect(hiddenNavProbeJs('123'), contains("'old' : 'new'"));
    expect(hiddenNavCommitted('new'), isTrue);
    expect(hiddenNavCommitted('"new"'), isTrue);
    expect(hiddenNavCommitted('old'), isFalse);
    expect(hiddenNavCommitted(null), isFalse);
  });

  test('§1344 reused window stamps, launches, waits commit, then runs', () {
    final String src = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    final int stamp = src.indexOf('hiddenNavStampJs(navStamp)');
    final int launch = src.indexOf('entry.webview.launch(url)');
    final int commit = src.indexOf('_waitForCommit(entry.webview, navStamp)');
    final int readiness = src.indexOf(
      'entry.ready = await _waitForCsrf(',
      launch,
    );
    expect(stamp, greaterThan(-1));
    expect(launch, greaterThan(stamp));
    expect(commit, greaterThan(launch));
    expect(readiness, greaterThan(commit));
    expect(src, contains("stage = 'wait-commit'"));
  });

  test('§1344 enrich batch budget reaches the executor, refused counted', () {
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('timeout: const Duration(seconds: 80)'));
    expect(src, contains('refused=\${hentaiDbEnrichBatchRefused(body)}'));
    expect(
      hentaiDbEnrichBatchRefused(
        '{"rows":[{"path":"/comics/a","status":200,"html":"x"},'
        '{"path":"/comics/b","status":0,"html":""},'
        '{"path":"/comics/c","status":403,"html":""}]}',
      ),
      2,
    );
    expect(hentaiDbEnrichBatchRefused('not json rows'), 0);
  });
}
