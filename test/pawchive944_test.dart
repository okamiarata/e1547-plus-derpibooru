import 'dart:io';

import 'package:e1547/post/data/pawchive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§944 Pawchive preview_only viewer', () {
    test('preview-only gif file/sample is the serving thumbnail', () {
      // Live shape 2026-12-24 patreon 173313852: gif,
      // preview_only, no server, no attachments; the
      // pawchive.pw/data URL 404s, thumbnail serves.
      final built = pawchivePostFromJson({
        'id': '173313852',
        'user': '132384745',
        'service': 'patreon',
        'title': 'Clip',
        'file': {
          'name': 'LuckyRabbitGif.gif',
          'path': '/77/fd/77fd.gif',
          'preview_only': true,
        },
        'attachments': <dynamic>[],
      });
      expect(built.post.ext, 'gif');
      expect(
        built.post.file,
        'https://img.pawchive.pw/thumbnail/data/77/fd/77fd.gif',
      );
      expect(built.post.sample, built.post.file);
      expect(built.post.preview, built.post.file);
    });

    test('preview-only children too; real server file unchanged', () {
      final built = pawchivePostFromJson({
        'id': '1',
        'user': '2',
        'service': 'patreon',
        'title': 'T',
        'file': {
          'name': 'a.png',
          'path': '/aa/bb/a.png',
          'server': 'https://n2.pawchive.pw',
        },
        'attachments': [
          {'name': 'b.png', 'path': '/cc/dd/b.png', 'preview_only': true},
        ],
      });
      // §869 ordering: the preview rides first.
      expect(
        built.post.file,
        'https://img.pawchive.pw/thumbnail/data/cc/dd/b.png',
      );
      expect(
        built.children.single.file,
        contains('n2.pawchive.pw/data/aa/bb/a.png'),
      );
    });
  });

  group('§944 Pawchive profile gate', () {
    test('in-flight dedupe and failure cooldown', () {
      final gate = PawchiveProfileGate();
      final now = DateTime(2026, 12, 24);
      expect(gate.tryAcquire('patreon/1', now: now), isTrue);
      expect(gate.tryAcquire('patreon/1', now: now), isFalse);
      gate.markFailed('patreon/1', now: now);
      expect(
        gate.tryAcquire('patreon/1', now: now.add(const Duration(minutes: 9))),
        isFalse,
      );
      expect(
        gate.tryAcquire('patreon/1', now: now.add(const Duration(minutes: 11))),
        isTrue,
      );
      gate.markDone('patreon/1');
      expect(gate.tryAcquire('patreon/1', now: now), isTrue);
    });

    test('429 backs off every profile, then recovers', () {
      final gate = PawchiveProfileGate();
      final now = DateTime(2026, 12, 24);
      expect(gate.tryAcquire('patreon/1', now: now), isTrue);
      gate.markFailed('patreon/1', rateLimited: true, now: now);
      expect(
        gate.tryAcquire('fanbox/2', now: now.add(const Duration(minutes: 1))),
        isFalse,
      );
      expect(
        gate.tryAcquire('fanbox/2', now: now.add(const Duration(minutes: 6))),
        isTrue,
      );
    });

    test('client enriches one at a time (§1370) through the gate', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains('wanted.skip(i).take(1)'));
      expect(client, contains('pawchiveProfileGate.tryAcquire(key)'));
      expect(client, contains('rate-limited-backoff'));
      expect(client, isNot(contains('wanted.take(20)')));
    });
  });
}
