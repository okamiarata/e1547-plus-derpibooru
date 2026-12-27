import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

String slice(String path, String start, [String? end]) {
  final String source = File(path).readAsStringSync();
  final int from = source.indexOf(start);
  expect(from, isNonNegative, reason: '$path missing $start');
  if (end == null) return source.substring(from);
  final int to = source.indexOf(end, from);
  expect(to, isNonNegative, reason: '$path missing $end');
  return source.substring(from, to);
}

void main() {
  test('§1075 streaming label is source · user like Gallery', () {
    StreamingSource source({
      String username = '',
      String secret = '',
      StreamingSourceKind kind = StreamingSourceKind.bilibili,
    }) => StreamingSource(
      id: 1,
      kind: kind,
      name: 'Bilibili',
      baseUrl: 'https://www.bilibili.com',
      username: username,
      secret: secret,
    );

    expect(
      streamingSourceSwitcherLabel(
        source(username: 'okamiarata', secret: 'saved'),
      ),
      'Bilibili · okamiarata',
    );
    // Signed in without a stored username never poses
    // as Anonymous (the Bilibili screenshot).
    expect(
      streamingSourceSwitcherLabel(source(secret: 'saved')),
      'Bilibili · Signed in',
    );
    expect(streamingSourceSwitcherLabel(source()), 'Bilibili · Anonymous');
    // A username alone is not a session.
    expect(
      streamingSourceSwitcherLabel(source(username: 'okamiarata')),
      'Bilibili · Anonymous',
    );
  });

  test('§1075 streaming feed centers the source button', () {
    final String browse = slice(
      'lib/studio/widget/streaming_sources.dart',
      'class _StreamingSourceBrowsePageState',
      'class MultimediaGallerySourcePage',
    );
    expect(
      browse,
      contains('Center(\n                    child: MultimediaSourcesButton('),
    );
    expect(
      browse,
      contains('if (widget.title != null || widget.channel != null)'),
    );
    // Login + refresh stay, in Streaming's order.
    expect(
      browse.indexOf('Icons.login_outlined'),
      lessThan(browse.indexOf('Icons.refresh')),
    );
    final String button = slice(
      'lib/studio/widget/streaming_sources.dart',
      'class MultimediaSourcesButton',
      'Future<void> showMultimediaSourcesSheet',
    );
    expect(button, contains('streamingSourceSwitcherLabel(currentSource!)'));
    expect(button, isNot(contains('currentSource!.name\n')));
  });

  test('§1075 gallery feeds get login + refresh like Streaming', () {
    final String appbar = File(
      'lib/post/widget/search/appbar.dart',
    ).readAsStringSync();
    expect(appbar, contains('class GalleryLoginRefreshButtons'));
    expect(appbar, contains('if (!sourceGuestOnly(identity.host))'));
    expect(appbar, contains('openIdentitySignIn(context, identity)'));
    expect(appbar, contains('.usePage(query: params.value.toQuery())'));
    expect(
      appbar.indexOf('Icons.login_outlined'),
      lessThan(appbar.indexOf('Icons.refresh')),
    );
    // Home, search/Hot/Favorites (PostPageAppBar) and
    // Twitter trends all carry the shared buttons.
    expect(appbar, contains('const GalleryLoginRefreshButtons()'));
    final String home = File(
      'lib/post/widget/search/home.dart',
    ).readAsStringSync();
    expect(home, contains('GalleryLoginRefreshButtons()'));
    expect(home, contains('Center(child: IdentitySwitcherButton())'));
    final String twitter = File(
      'lib/post/widget/search/twitter.dart',
    ).readAsStringSync();
    expect(twitter, contains('GalleryLoginRefreshButtons('));
  });
}
