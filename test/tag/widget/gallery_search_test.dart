import 'package:e1547/identity/identity.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  group('tagGallerySearchQuery (§126)', () {
    test('kink keeps F-List form on F-List, normalized elsewhere', () {
      const String tag = 'custom_fetish:"(Canon characters.)"';
      expect(
        tagGallerySearchQuery(tag, 'https://www.f-list.net'),
        'custom_fetish:(Canon characters)',
      );
      expect(
        tagGallerySearchQuery(tag, 'https://e621.net'),
        'canon_characters',
      );
    });

    test('gender/sexuality keep field on F-List only', () {
      expect(
        tagGallerySearchQuery('gender:male', 'https://www.f-list.net'),
        'gender:male',
      );
      expect(
        tagGallerySearchQuery('sexuality:bisexual', 'https://e621.net'),
        'bisexual',
      );
    });
  });

  group('pool search sources (§128)', () {
    test('only sources with a real pool search', () {
      for (final String host in [
        'https://www.f-list.net',
        'https://tailspace.com',
        'https://www.pixiv.net',
        'https://www.pixiv.net/r18',
        'https://e621.net',
        'https://e926.net',
        'https://blep.art',
        'https://derpibooru.org',
        'https://yerf.metafur.org',
        'https://www.wilddream.net',
      ]) {
        expect(hostHasPoolSearch(host), isTrue, reason: host);
      }
      for (final String host in [
        'https://bsky.app',
        'https://www.deviantart.com',
        'https://www.furaffinity.net',
        'https://sofurry.com',
        'https://booth.pm',
        'https://www.fanbox.cc',
        'https://artistalley.org',
      ]) {
        expect(hostHasPoolSearch(host), isFalse, reason: host);
      }
    });
  });

  group('linked search source (§127)', () {
    test('linked item keeps chosen source and identity', () {
      const CharacterLinkedItem item = CharacterLinkedItem(
        kind: 'pool',
        ref: 'legoshi',
        title: 'legoshi · f-list.net',
        source: 'https://www.f-list.net',
        identityId: 7,
      );
      final CharacterLinkedItem restored = CharacterLinkedItem.fromJson(
        item.toJson(),
      );
      expect(restored, item);
      expect(restored.isSearch, isTrue);
      // Same tag on another source is a different link.
      expect(
        restored ==
            const CharacterLinkedItem(
              kind: 'pool',
              ref: 'legoshi',
              source: 'https://e621.net',
              identityId: 8,
            ),
        isFalse,
      );
      // Pasted link: exact host kept, not a search.
      const CharacterLinkedItem pasted = CharacterLinkedItem(
        kind: 'post',
        ref: 'https://e621.net/posts/1',
        source: 'e621.net',
      );
      expect(pasted.isSearch, isFalse);
      // Pre-§127 JSON still loads.
      expect(
        CharacterLinkedItem.fromJson(const {
          'kind': 'post',
          'ref': 'legoshi',
          'title': 'legoshi',
        }).source,
        isEmpty,
      );
    });
  });

  setUpAll(initializeTestApp);
  late TestEnvironment env;
  setUp(() async => env = await TestEnvironment.start());
  tearDown(() => env.dispose());

  displayTest('kink About offers Search in Gallery, no wiki error', (
    tester,
  ) async {
    await tester.runAsync(
      () => tester.pumpWidget(
        env.app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTagSearchPrompt(
                  context: context,
                  tag: 'custom_fetish:"(Canon characters.)"',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await env.settle(tester, animating: true);

    expect(find.text('Search in Gallery'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Bookmark'), findsOneWidget);
    expect(find.text('unable to retrieve wiki entry'), findsNothing);
    expect(find.textContaining('no wiki entry'), findsOneWidget);
  });

  displayTest('source picker lists F-List first and returns the choice', (
    tester,
  ) async {
    final IdentityClient identities = IdentityClient(database: env.sqlite);
    addTearDown(identities.dispose);
    await tester.runAsync(() async {
      await identities.add(
        const IdentityRequest(host: 'https://e621.net', username: 'okami'),
      );
      await identities.add(
        const IdentityRequest(
          host: 'https://www.f-list.net',
          username: 'okamiarata',
        ),
      );
    });
    Identity? chosen;
    await tester.runAsync(
      () => tester.pumpWidget(
        env.app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await pickGallerySourceIdentity(
                    context,
                    title: 'Search posts in Gallery',
                  );
                },
                child: const Text('pick'),
              ),
            ),
          ),
          providers: [
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ],
        ),
      ),
    );
    await tester.tap(find.text('pick'));
    await env.settle(tester, animating: true);

    expect(find.text('Search posts in Gallery'), findsOneWidget);
    final double fListY = tester
        .getTopLeft(find.textContaining('f-list').first)
        .dy;
    final double e621Y = tester
        .getTopLeft(find.textContaining('e621').first)
        .dy;
    expect(fListY, lessThan(e621Y));

    await tester.tap(find.textContaining('f-list').first);
    await env.settle(tester, animating: true);
    expect(chosen?.host, 'https://www.f-list.net');
  });
}
