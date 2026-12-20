import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/widget/media_kind_badge.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §725–§731 (Okami 2026-12-19 20:04–20:10 CST,
/// testing the §709–§722 APK): video title too big,
/// LIVE badge inconsistent (accent, not red), cards
/// without the translucent strip, website-session
/// check lit as guest on Anikoto AND Kick, Anikoto
/// guest catalog empty on the old domain, Picarto
/// "NO THUMBNAIL YET" cards, playback bar X dead
/// under a modal.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('§725 titles at normal UI size, truncated', () {
    final String playlist = read('lib/studio/widget/playlist.dart');
    expect(playlist, contains('titleMedium'));
    final String viewer = read('lib/studio/widget/media_viewer.dart');
    expect(viewer, contains('titleMedium'));
  });

  testWidgets('§726 LiveBadge uses the theme accent', (tester) async {
    const Color accent = Color(0xFF7C4DFF);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.dark(primary: accent)),
        home: const Scaffold(body: LiveBadge()),
      ),
    );
    final Container box = tester.widget<Container>(
      find.descendant(
        of: find.byType(LiveBadge),
        matching: find.byType(Container),
      ),
    );
    final BoxDecoration decoration = box.decoration! as BoxDecoration;
    expect(decoration.color, accent);
    expect(find.text('LIVE'), findsOneWidget);
    // No red LIVE box / grey Live chip left behind.
    final String playlist = read('lib/studio/widget/playlist.dart');
    expect(playlist, contains('LiveBadge'));
    final String cards = read('lib/studio/widget/streaming_sources.dart');
    expect(cards, contains('LiveBadge'));
    expect(cards, isNot(contains("label: Text(context.tr('Live'))")));
  });

  test('§727 Streaming cards use the translucent strip', () {
    final String cards = read('lib/studio/widget/streaming_sources.dart');
    expect(cards, contains('TranslucentCoverStrip('));
  });

  group('§728 guest never lights the website-session check', () {
    test('Anikoto guest DOM with Sign in + member hrefs', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'guest-value'},
          pageHtml:
              '<button>Sign in</button>'
              '<a href="/member/watch-list">Watch List</a>'
              '<a href="/auth/logout">x</a>',
          pageUrl: 'https://anikoto.cz/latest-updated',
          host: 'anikoto.cz',
        ),
        isFalse,
      );
    });

    test('Kick guest with Iniciar sesión visible', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'guest-value'},
          pageHtml:
              '<button>Iniciar sesión</button>'
              '<button>Regístrate</button>'
              '<a href="/settings/profile">Profile</a>',
          pageUrl: 'https://kick.com/',
          host: 'kick.com',
        ),
        isFalse,
      );
    });

    test('generic guest prompt vetoes href markers', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'guest-value'},
          pageHtml:
              '<button>Sign in</button>'
              '<a href="/account">Account</a>',
          pageUrl: 'https://example.com/',
          host: 'example.com',
        ),
        isFalse,
      );
    });

    test('real signed-in page still lights', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'session': 'real-value'},
          pageHtml:
              '<a href="/account">Account</a>'
              '<button>Log out</button>',
          pageUrl: 'https://example.com/',
          host: 'example.com',
        ),
        isTrue,
      );
    });

    test('Anikoto proof is the user-panel endpoint', () async {
      final Dio guest = Dio()
        ..httpClientAdapter = _FakeAdapter('<a href="/auth/login">Sign in</a>');
      expect(
        await anikotoSessionAuthenticated(const {
          'session': 'guest',
        }, dio: guest),
        isFalse,
      );
      final Dio signed = Dio()
        ..httpClientAdapter = _FakeAdapter(
          '{"result":{"html":"<a href=\\"/member/watch-list\\">'
          'Watch List</a><a href=\\"/auth/logout\\">Logout</a>"}}',
        );
      expect(
        await anikotoSessionAuthenticated(const {
          'session': 'real',
        }, dio: signed),
        isTrue,
      );
    });

    test('Kick proof is the session route', () async {
      final Dio guest = Dio()
        ..httpClientAdapter = _FakeAdapter('{"data":null}', status: 401);
      expect(
        await kickSessionAuthenticated(const {'session': 'guest'}, dio: guest),
        isFalse,
      );
      final Dio signed = Dio()
        ..httpClientAdapter = _FakeAdapter('{"data":{"session_id":"abc"}}');
      expect(
        await kickSessionAuthenticated(const {'session': 'real'}, dio: signed),
        isTrue,
      );
    });
  });

  group('§729 Anikoto on anikoto.cz', () {
    const StreamingSource anikoto = StreamingSource(
      name: 'Anikoto',
      kind: StreamingSourceKind.anikoto,
      baseUrl: 'https://anikoto.cz/latest-updated',
    );

    test('cards parse from cz/bz/site hrefs, normalized', () {
      final List<StreamingEntry> entries = parseAnikotoCards(
        '<a href="https://anikoto.cz/watch/one-abc12">'
        '<img src="https://cdn.example/1.jpg" alt="One"></a>'
        '<a href="https://anikototv.bz/watch/two-def34">'
        '<img src="https://cdn.example/2.jpg" alt="Two"></a>'
        '<a href="https://anikoto.site/watch/three-ghi56">'
        '<img src="https://cdn.example/3.jpg" alt="Three"></a>',
        anikoto,
      );
      expect(entries, hasLength(3));
      for (final StreamingEntry entry in entries) {
        expect(entry.url, startsWith('https://anikoto.cz/watch/'));
      }
    });

    test('saved old-domain account migrates by URL', () {
      expect(
        anikotoCanonicalUrl('https://anikototv.bz/home'),
        'https://anikoto.cz/latest-updated',
      );
      expect(
        anikotoCanonicalUrl('https://anikoto.site/watch/x-abc12'),
        'https://anikoto.cz/watch/x-abc12',
      );
      expect(isAnikotoHost('anikoto.cz'), isTrue);
      expect(isAnikotoHost('evil.example'), isFalse);
    });

    test('no old-domain copy left in UI strings', () {
      final String widget = read('lib/studio/widget/streaming_sources.dart');
      expect(widget, isNot(contains('anikototv.bz')));
    });
  });

  test('§730 Picarto preview prefers the real web variant', () {
    const StreamingSource picarto = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );
    final List<StreamingEntry> entries = parsePicartoOnline([
      {
        'name': 'jesonite',
        'title': 'Live',
        'avatar': 'https://images.picarto.tv/avatar.jpg',
        'thumbnails': {
          'web':
              'https://thumb-us-losangeles.picarto.tv/thumbnail/jesonite.jpg',
          'web_large':
              'https://thumb-us-losangeles.picarto.tv/thumbnail/jesonite_720.jpg',
          'mobile':
              'https://thumb-us-losangeles.picarto.tv/thumbnail/jesonite_mobile.jpg',
          'tablet':
              'https://thumb-us-losangeles.picarto.tv/thumbnail/jesonite_tablet.jpg',
        },
      },
    ], picarto);
    expect(entries.single.thumbnailUrl, contains('/thumbnail/jesonite.jpg?t='));
    expect(entries.single.thumbnailUrl, isNot(contains('_720')));
    // Own placeholder with avatar when no preview.
    final String cards = read('lib/studio/widget/streaming_sources.dart');
    expect(cards, contains('_cardPlaceholder'));
  });

  test('§731 bar X rides above the modal layer and stops', () {
    final String playlist = read('lib/studio/widget/playlist.dart');
    expect(playlist, contains('_closeBar'));
    expect(playlist, contains('pauseEmbed: true'));
    expect(playlist, contains('modalMenus > 0'));
    // The overlay X is outside the IgnorePointer body.
    final int ignore = playlist.indexOf('IgnorePointer(');
    final int overlay = playlist.indexOf("tooltip: context.tr('Close bar')");
    expect(overlay, greaterThan(ignore));
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200});

  final String body;
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(body, status);

  @override
  void close({bool force = false}) {}
}
