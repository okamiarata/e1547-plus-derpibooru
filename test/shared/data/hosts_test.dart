import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a link finds the favicon of its site by host, alias or parent', () {
    expect(
      getFaviconHost('https://www.furaffinity.net/view/1'),
      'furaffinity.net',
    );
    expect(getFaviconHost('https://x.com/artist/status/1'), 'twitter.com');
    expect(getFaviconHost('https://pbs.twimg.com/media/a.png'), 'twitter.com');
    expect(
      getFaviconHost('https://d.furaffinity.net/art/a.png'),
      'furaffinity.net',
    );
    expect(getFaviconHost('https://pawb.fun/@artist'), 'mastodon.social');
    expect(getFaviconHost('https://www.bilibili.com/opus/1'), 'bilibili.com');
    expect(getFaviconHost('https://example.org/a'), isNull);
    // Phone evidence 2026-12-07: WildDream/anthro.art showed
    // no source icon. Every preset source must resolve to a
    // bundled favicon asset.
    expect(getFaviconHost('https://anthro.art/'), 'anthro.art');
    expect(getFaviconHost('https://www.wilddream.net/'), 'wilddream.net');
    expect(getFaviconHost('https://db.fursuit.me/'), 'db.fursuit.me');
    for (final SourcePreset preset in sourcePresets) {
      final String? favicon = getFaviconHost(preset.host);
      expect(favicon, isNotNull, reason: preset.name);
      expect(
        File('assets/icon/favicons/$favicon.png').existsSync(),
        isTrue,
        reason: '${preset.name} -> $favicon',
      );
    }
  });
}
