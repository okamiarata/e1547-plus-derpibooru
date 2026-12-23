import 'dart:async';
import 'dart:io';

import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

/// §928 (Okami 2026-12-23 09:42 CST, log PC
/// `2026-12-23-09-42-15-334.jsonl`): Haven's probe
/// leg died in ~385 ms with outcome `failed` and
/// VideoOpenTiming fallback-window — not `none-*`
/// and not a named stream refused. The exception
/// was swallowed into that one word at every leg,
/// the desktop executor logged only success, a
/// launch failure poisoned the host's hidden
/// window entry, and the same site arrived under
/// three host spellings (three windows/queues).
void main() {
  test('§928 failure outcome names its class', () {
    expect(
      hiddenSessionFailureOutcome(TimeoutException('x')),
      'failed-timeout',
    );
    expect(
      hiddenSessionFailureOutcome(
        Exception('PlatformException(javascript_error, boom)'),
      ),
      'failed-javascript',
    );
    expect(
      hiddenSessionFailureOutcome(
        Exception('PlatformException(browser_closed, gone)'),
      ),
      'failed-browser-closed',
    );
    expect(
      hiddenSessionFailureOutcome(
        StateError('A website write is already running.'),
      ),
      'failed-pending',
    );
    expect(
      hiddenSessionFailureOutcome(
        UnsupportedError(
          'The website helper could not load the site — the bot '
          'check did not complete',
        ),
      ),
      'failed-not-ready',
    );
    expect(
      hiddenSessionFailureOutcome(
        UnsupportedError('Website page script needs an https URL.'),
      ),
      'failed-bad-url',
    );
    expect(
      hiddenSessionFailureOutcome(UnsupportedError('other')),
      'failed-unsupported',
    );
    expect(hiddenSessionFailureOutcome(StateError('x')), 'failed-state');
    expect(hiddenSessionFailureOutcome(Exception('x')), 'failed-other');
  });

  test('§928 one hidden window per real host', () {
    // The three spellings in Okami's log collapse.
    expect(hiddenSessionHostKey('toonkotsu.com'), 'toonkotsu.com');
    expect(hiddenSessionHostKey('https://toonkotsu.com/'), 'toonkotsu.com');
    expect(hiddenSessionHostKey('https://toonkotsu.com'), 'toonkotsu.com');
    expect(hiddenSessionHostKey('hentaihaven.xxx'), 'hentaihaven.xxx');
    // Subdomains stay distinct hosts.
    expect(
      hiddenSessionHostKey('https://cms.hentaihaven.xxx/'),
      'cms.hentaihaven.xxx',
    );
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains('hiddenSessionHostKey(host)'));
  });

  test('§928 failed leg logs stage and class at info', () {
    final String desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains("'stage': stage"));
    expect(desktop, contains("'outcome': hiddenSessionFailureOutcome(error)"));
    expect(desktop, contains(".info('Hidden web session leg'"));
    expect(desktop, isNot(contains(".debug('Hidden web session leg'")));
    // A launch that throws drops the poisoned entry.
    expect(desktop, contains('_webviews.remove(host)'));
    // Evaluate racing the first navigation retries once.
    expect(desktop, contains('§928: evaluating while the fresh window'));
  });

  test('§928 probes retry a fast death, classified', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Shared fast-retry helper, used by every probe
    // sibling: AniPM page, Anikoto, Hanime, Haven x2,
    // plus §930 AniPM embed page.
    expect(video, contains('_runProbeWithFastRetry'));
    expect('_runProbeWithFastRetry('.allMatches(video).length, 7);
    expect(video, contains('Duration(seconds: 10)'));
    // No bare failed outcome survives in the legs.
    expect(video, isNot(contains("outcome = 'failed'")));
    expect(video, isNot(contains("'outcome': 'failed'")));
    expect(
      'hiddenSessionFailureOutcome(error)'.allMatches(video).length,
      greaterThanOrEqualTo(6),
    );
  });
}
