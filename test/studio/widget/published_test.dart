import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 22 published-works UI: the pure logic behind
/// PublishedWorksPage — the per-host uploader search tag (the e621
/// `user:` fix), the source-eligibility check, the filter logic
/// including Art Trades, the badge icons, the manual title
/// fallback, and the URL-parse → manual-insert flow. Widget
/// rendering itself still needs a real device (see PHILOMENA.md,
/// "What Okami must test").
void main() {
  group('publishedWorksSearchTags', () {
    test('e621-family hosts search by user:, the rest by uploader:', () {
      expect(
        publishedWorksSearchTags(host: 'e621.net', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(host: 'e926.net', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(host: 'blep.art', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(
          host: 'https://e621.net',
          username: 'okamiarata',
        ),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(
          host: 'derpibooru.org',
          username: 'okamiarata',
        ),
        'uploader:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(
          host: 'furaffinity.net',
          username: 'okamiarata',
        ),
        'uploader:okamiarata order:id_desc',
      );
    });
  });

  group('isPublishedWorksHost', () {
    test('Philomena, Danbooru family and FurAffinity are sources', () {
      expect(isPublishedWorksHost('derpibooru.org'), isTrue);
      expect(isPublishedWorksHost('https://tantabus.ai'), isTrue);
      expect(isPublishedWorksHost('furbooru.org'), isTrue);
      expect(isPublishedWorksHost('e621.net'), isTrue);
      expect(isPublishedWorksHost('e926.net'), isTrue);
      expect(isPublishedWorksHost('blep.art'), isTrue);
      expect(isPublishedWorksHost('furaffinity.net'), isTrue);
    });

    test('anything else is skipped', () {
      expect(isPublishedWorksHost('example.com'), isFalse);
      expect(isPublishedWorksHost('danbooru.donmai.us'), isFalse);
      expect(isPublishedWorksHost(''), isFalse);
    });
  });

  group('PublishedWorkFilter', () {
    test('fromKind defaults each page to its own filter', () {
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.commission),
        PublishedWorkFilter.commission,
      );
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.artwork),
        PublishedWorkFilter.artwork,
      );
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.artTrade),
        PublishedWorkFilter.artTrade,
      );
    });

    test('matchesPost filters by mark, artTrade included', () {
      const Map<PublishedWorkKind?, PublishedWorkFilter> cases = {
        null: PublishedWorkFilter.uncategorized,
        PublishedWorkKind.commission: PublishedWorkFilter.commission,
        PublishedWorkKind.artwork: PublishedWorkFilter.artwork,
        PublishedWorkKind.artTrade: PublishedWorkFilter.artTrade,
      };
      for (final MapEntry<PublishedWorkKind?, PublishedWorkFilter> entry
          in cases.entries) {
        for (final PublishedWorkFilter filter in PublishedWorkFilter.values) {
          expect(
            filter.matchesPost(entry.key),
            filter == PublishedWorkFilter.all || filter == entry.value,
            reason: 'filter $filter on mark ${entry.key}',
          );
        }
      }
      // An art-trade mark is not an artwork.
      expect(
        PublishedWorkFilter.artwork.matchesPost(PublishedWorkKind.artTrade),
        isFalse,
      );
    });

    test('matchesManual never matches uncategorized', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(PublishedWorkFilter.uncategorized.matchesManual(kind), isFalse);
        expect(PublishedWorkFilter.all.matchesManual(kind), isTrue);
        expect(PublishedWorkFilter.fromKind(kind).matchesManual(kind), isTrue);
      }
      expect(
        PublishedWorkFilter.artTrade.matchesManual(PublishedWorkKind.artwork),
        isFalse,
      );
    });

    test('labels', () {
      expect(PublishedWorkFilter.all.label, 'All');
      expect(PublishedWorkFilter.commission.label, 'Commissions');
      expect(PublishedWorkFilter.artwork.label, 'Artworks');
      expect(PublishedWorkFilter.artTrade.label, 'Art Trades');
      expect(PublishedWorkFilter.uncategorized.label, 'Uncategorized');
      expect(PublishedWorkFilter.ych.label, 'YCH');
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.ych),
        PublishedWorkFilter.ych,
      );
    });
  });

  group('publishedWorkKindIcon', () {
    test('one distinct icon per kind, bookmark when unmarked', () {
      expect(publishedWorkKindIcon(null), Icons.bookmark_border);
      expect(
        publishedWorkKindIcon(PublishedWorkKind.commission),
        Icons.handshake,
      );
      expect(publishedWorkKindIcon(PublishedWorkKind.artwork), Icons.palette);
      expect(
        publishedWorkKindIcon(PublishedWorkKind.artTrade),
        Icons.swap_horiz,
      );
      expect(
        {
          publishedWorkKindIcon(null),
          publishedWorkKindIcon(PublishedWorkKind.commission),
          publishedWorkKindIcon(PublishedWorkKind.artwork),
          publishedWorkKindIcon(PublishedWorkKind.artTrade),
        }.length,
        4,
      );
    });
  });

  group('manual titles', () {
    test('fallback title names the post and host', () {
      expect(
        manualPublishedFallbackTitle(host: 'e621.net', postId: 42),
        'Post #42 on e621.net',
      );
    });

    test('first non-empty description line wins', () {
      expect(
        manualTitleFromDescription(
          '\n  Twilight portrait  \nsecond line',
          host: 'derpibooru.org',
          postId: 1,
        ),
        'Twilight portrait',
      );
      expect(
        manualTitleFromDescription(
          'Only line',
          host: 'derpibooru.org',
          postId: 1,
        ),
        'Only line',
      );
    });

    test('empty description falls back', () {
      expect(
        manualTitleFromDescription(
          '  \n\n ',
          host: 'furaffinity.net',
          postId: 5,
        ),
        'Post #5 on furaffinity.net',
      );
      expect(
        manualTitleFromDescription('', host: 'e621.net', postId: 3),
        'Post #3 on e621.net',
      );
    });

    test('long lines are cut to 80 characters', () {
      final String long = 'x' * 100;
      final String title = manualTitleFromDescription(
        long,
        host: 'e621.net',
        postId: 3,
      );
      expect(title.length, 80);
      expect(title.endsWith('…'), isTrue);
      final String exact = 'y' * 80;
      expect(
        manualTitleFromDescription(exact, host: 'e621.net', postId: 3),
        exact,
      );
    });
  });

  group('manual add by URL (parse → insert flow)', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('published-ui');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (MethodCall call) async {
              if (call.method == 'getApplicationSupportDirectory') {
                return supportDir.path;
              }
              return null;
            },
          );
    });

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await supportDir.delete(recursive: true);
    });

    test('an e621 URL becomes an art-trade manual entry', () async {
      final parsed = parsePublishedPostUrl('https://e621.net/posts/42');
      expect(parsed, isNotNull);
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: parsed!.host,
          postId: parsed.postId,
          kind: PublishedWorkKind.artTrade,
          title: manualTitleFromDescription(
            'Trade with Luna',
            host: parsed.host,
            postId: parsed.postId!,
          ),
          url: parsed.url,
          thumbnailUrl: 'https://static1.e621.net/data/preview/42.jpg',
        ),
      );
      final ManualPublishedWork? got = await repository.getManualPublished(id);
      expect(got?.host, 'e621.net');
      expect(got?.postId, 42);
      expect(got?.kind, PublishedWorkKind.artTrade);
      expect(got?.title, 'Trade with Luna');
      expect(got?.url, 'https://e621.net/posts/42');
      expect(got?.thumbnailUrl, 'https://static1.e621.net/data/preview/42.jpg');
      expect(got?.isLocalFile, isFalse);
      expect(
        (await repository.allManualPublished(
          kind: PublishedWorkKind.artTrade,
        )).length,
        1,
      );
      // Re-categorize via the badge menu's update path.
      await repository.updateManualPublished(
        got!.copyWith(kind: PublishedWorkKind.artwork),
      );
      expect(
        (await repository.getManualPublished(id))?.kind,
        PublishedWorkKind.artwork,
      );
      expect(
        (await repository.allManualPublished(kind: PublishedWorkKind.artTrade)),
        isEmpty,
      );
    });

    test('an unresolvable post stores the fallback title', () async {
      final parsed = parsePublishedPostUrl(
        'https://derpibooru.org/images/3942193',
      );
      expect(parsed, isNotNull);
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: parsed!.host,
          postId: parsed.postId,
          kind: PublishedWorkKind.commission,
          title: manualTitleFromDescription(
            '',
            host: parsed.host,
            postId: parsed.postId!,
          ),
          url: parsed.url,
        ),
      );
      final ManualPublishedWork? got = await repository.getManualPublished(id);
      expect(got?.title, 'Post #3942193 on derpibooru.org');
      expect(got?.thumbnailUrl, isNull);
    });

    test('a bad URL never reaches the repository', () async {
      expect(parsePublishedPostUrl('https://example.com/images/1'), isNull);
      expect(parsePublishedPostUrl('not a url'), isNull);
      expect((await repository.allManualPublished()), isEmpty);
    });
  });

  group('PublishedWorkFilter fanArt', () {
    test('fromKind defaults the Fan Arts page to its own filter', () {
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.fanArt),
        PublishedWorkFilter.fanArt,
      );
      expect(PublishedWorkFilter.fanArt.label, 'Fan Arts');
      expect(publishedWorkKindIcon(PublishedWorkKind.fanArt), Icons.favorite);
    });

    test('only fanArt marks and entries pass the fanArt filter', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(
          PublishedWorkFilter.fanArt.matchesPost(kind),
          kind == PublishedWorkKind.fanArt,
        );
        expect(
          PublishedWorkFilter.fanArt.matchesManual(kind),
          kind == PublishedWorkKind.fanArt,
        );
      }
      expect(PublishedWorkFilter.fanArt.matchesPost(null), isFalse);
      expect(
        PublishedWorkFilter.all.matchesPost(PublishedWorkKind.fanArt),
        isTrue,
      );
      expect(
        PublishedWorkFilter.all.matchesManual(PublishedWorkKind.fanArt),
        isTrue,
      );
      expect(
        PublishedWorkFilter.uncategorized.matchesManual(
          PublishedWorkKind.fanArt,
        ),
        isFalse,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.ych),
        isTrue,
      );
      expect(
        PublishedWorkFilter.ych.matchesManual(PublishedWorkKind.ych),
        isTrue,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.fanArt),
        isFalse,
      );
      expect(PublishedWorkFilter.uncategorized.matchesPost(null), isTrue);
    });
  });
}
