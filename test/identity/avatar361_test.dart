import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Identity _identity({
  String host = 'https://inkbunny.net',
  String? username,
  Map<String, String>? headers,
}) => Identity(id: 1, host: host, username: username, headers: headers);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('§361 guest vs signed-in missing avatar are distinct', () {
    expect(
      identityAvatarKind(_identity(), avatarUrl: null),
      IdentityAvatarKind.guest,
    );
    expect(
      identityAvatarKind(_identity(username: 'okamiarata'), avatarUrl: null),
      IdentityAvatarKind.signedInMissing,
    );
    expect(
      identityAvatarKind(
        _identity(username: 'okamiarata'),
        avatarUrl: 'https://example.com/a.png',
      ),
      IdentityAvatarKind.image,
    );
  });

  test('§361 persisted avatar refreshes monthly, not every open', () {
    final DateTime now = DateTime.utc(2026, 12, 14);
    Identity checked(DateTime at) => _identity(
      username: 'okamiarata',
      headers: {identityAvatarCheckedAtHeader: at.toIso8601String()},
    );
    expect(
      identityAvatarNeedsRefresh(
        _identity(username: 'okamiarata'),
        avatarUrl: null,
        now: now,
      ),
      isTrue,
    );
    expect(
      identityAvatarNeedsRefresh(
        checked(now.subtract(const Duration(days: 1))),
        avatarUrl: 'https://example.com/a.png',
        now: now,
      ),
      isFalse,
    );
    expect(
      identityAvatarNeedsRefresh(
        checked(now.subtract(const Duration(days: 31))),
        avatarUrl: 'https://example.com/a.png',
        now: now,
      ),
      isTrue,
    );
    expect(
      identityAvatarNeedsRefresh(_identity(), avatarUrl: null, now: now),
      isFalse,
    );
    expect(
      identityAvatarNeedsRefresh(
        checked(now),
        avatarUrl: 'https://example.com/a.png',
        now: now,
        force: true,
      ),
      isTrue,
    );
  });

  test('§361 session save invalidates, check stamp does not', () {
    final Identity before = _identity(
      username: 'okamiarata',
      headers: const {identityAvatarCheckedAtHeader: '2026-12-14T00:00:00Z'},
    );
    final Identity stamped = _identity(
      username: 'okamiarata',
      headers: const {identityAvatarCheckedAtHeader: '2026-12-15T00:00:00Z'},
    );
    final Identity saved = _identity(
      username: 'okamiarata',
      headers: const {
        identityAvatarCheckedAtHeader: '2026-12-14T00:00:00Z',
        'Cookie': 'session=redacted',
      },
    );
    expect(identityAvatarInvalidated(before, stamped), isFalse);
    expect(identityAvatarInvalidated(before, saved), isTrue);
    expect(
      identityWithoutAvatarCheck(saved).headers,
      isNot(contains(identityAvatarCheckedAtHeader)),
    );
  });

  test('§361 DEV wins over CUSTOM, custom host alone is CUSTOM', () async {
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'Mine',
      host: 'example.com',
      artist: 'Me',
      sections: [
        JsonGallerySection(
          label: 'Art',
          jsonUrl: 'https://example.com/art.json',
          detailTemplate: 'https://example.com/detail?id={id}',
        ),
      ],
    );
    await JsonGallerySpecs.instance.save(spec);
    addTearDown(() => JsonGallerySpecs.instance.remove('example.com'));
    expect(
      identitySourceKind(
        _identity(host: 'https://example.com', username: 'me'),
      ),
      IdentitySourceKind.dev,
    );
    expect(
      identitySourceKind(
        _identity(host: 'https://tailspace.com', username: 'me'),
      ),
      IdentitySourceKind.custom,
    );
    expect(identitySourceKind(_identity(username: 'me')), isNull);
  });

  test('§361 BOOTH shop avatar parses from shop page', () {
    final User? user = boothUserFromShopHtml(
      '<span class="shop-name-label">Shop</span>'
      '<img class="user-avatar" src="//booth.pximg.net/avatar.jpg">'
      '<li class="item-card"></li>',
      shop: 'shop',
    );
    expect(user?.avatarUrl, 'https://booth.pximg.net/avatar.jpg');
  });

  testWidgets('§361/§382 hexagon placeholder, question only when asked', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              EaredAvatarPlaceholder(ears: IdentityAvatarEars.dog),
              EaredAvatarPlaceholder(
                ears: IdentityAvatarEars.wolf,
                question: true,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('?'), findsOneWidget);
    expect(find.byType(EaredAvatarPlaceholder), findsNWidgets(2));
    // §382: both keep the original white hexagon, adapted
    // with the avatar silhouette inside — guest (dog, no ?)
    // and named-missing (wolf, ? beside it) alike.
    expect(
      find.byKey(const ValueKey('hexagon-avatar-placeholder')),
      findsNWidgets(2),
    );
  });

  testWidgets('§483 silhouette reads on white hexagon in both themes', (
    tester,
  ) async {
    // The hexagon is white in every theme, so the silhouette
    // must stay dark in every theme (dark theme used to paint
    // it near-white and it vanished).
    expect(EaredAvatarPlaceholder.hexagonColor, Colors.white);
    expect(
      EaredAvatarPlaceholder.silhouetteColor.computeLuminance(),
      lessThan(0.12),
    );
    for (final ThemeData theme in [ThemeData.light(), ThemeData.dark()]) {
      for (final IdentityAvatarEars ears in IdentityAvatarEars.values) {
        final GlobalKey boundaryKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: EaredAvatarPlaceholder(radius: 40, ears: ears),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final ByteData? bytes = await tester.runAsync<ByteData?>(() async {
          final RenderRepaintBoundary boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final ui.Image image = await boundary.toImage();
          return image.toByteData();
        });
        expect(bytes, isNotNull);
        int channel(int x, int y, int c) =>
            bytes!.getUint8((y * 80 + x) * 4 + c);
        // Head centre: dark silhouette, not white-on-white.
        expect(channel(40, 37, 0), lessThan(120), reason: '$ears head R');
        expect(channel(40, 37, 1), lessThan(120), reason: '$ears head G');
        expect(channel(40, 37, 2), lessThan(140), reason: '$ears head B');
        // Near the top vertex: the hexagon itself stays white.
        expect(channel(40, 5, 0), greaterThan(240), reason: '$ears hex R');
        expect(channel(40, 5, 1), greaterThan(240), reason: '$ears hex G');
        expect(channel(40, 5, 2), greaterThan(240), reason: '$ears hex B');
      }
    }
    // EmptyAvatar (every Avatar fallback) is the same shared
    // placeholder, so the sweep lands everywhere at once.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: EmptyAvatar())),
    );
    expect(find.byType(EaredAvatarPlaceholder), findsOneWidget);
  });
}
