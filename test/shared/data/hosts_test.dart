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
    // BOOTH showed the generic globe (Okami, 2026-12-12 §146).
    expect(getFaviconHost('https://booth.pm/'), 'booth.pm');
    expect(getFaviconHost('https://shop.booth.pm/'), 'booth.pm');
    // Linked wiki showed the generic globe (Okami, 2026-12-12
    // §163): built-in wikis resolve to their real favicon.
    expect(
      getFaviconHost('https://mlp.fandom.com/wiki/Twilight_Sparkle'),
      'fandom.com',
    );
    for (final String host in [
      'wikipedia.org',
      'equestripedia.org',
      'urbandictionary.com',
      'getfursu.it',
    ]) {
      expect(getFaviconHost('https://en.$host/wiki/X'), host);
      expect(
        File('assets/icon/favicons/$host.png').existsSync(),
        isTrue,
        reason: host,
      );
    }
    // Agreed Custom Hosts resolve to bundled favicons too
    // (Tailspace showed the generic globe, 2026-12-08),
    // without becoming presets.
    for (final String host in [
      'tailspace.com',
      'furpic.net',
      'artistalley.org',
      'furych.com',
      'ych.art',
      'commissions.gg',
      'vgen.co',
      'furforge.com',
      'furtrack.com',
    ]) {
      expect(getFaviconHost('https://$host/'), host);
      expect(
        File('assets/icon/favicons/$host.png').existsSync(),
        isTrue,
        reason: host,
      );
    }
    expect(
      getFaviconHost('https://pics.tailspace.com/comics/1/a.jpg'),
      'tailspace.com',
    );
    // §296: WikiFur/Fanlore showed the generic globe in the
    // wiki menu — no bundled asset, so SiteFavicon loads the
    // site's own favicon for exactly these known hosts.
    expect(
      networkFaviconCandidates['en.wikifur.com']!.first,
      'https://en.wikifur.com/favicon.png',
    );
    expect(
      networkFaviconCandidates['es.wikifur.com'],
      contains('https://en.wikifur.com/favicon.png'),
    );
    expect(
      networkFaviconCandidates['fanlore.org']!.first,
      'https://fanlore.org/favicon.ico',
    );
    expect(networkFaviconCandidates['example.org'], isNull);
    // §318: Fimfiction showed the generic book in Fanfic
    // sources — its real icon is on static.fimfiction.net,
    // not www /favicon.ico.
    for (final String host in [
      'fimfiction.net',
      'www.fimfiction.net',
      'static.fimfiction.net',
    ]) {
      expect(
        networkFaviconCandidates[host]!.first,
        'https://static.fimfiction.net/images/favicon.png?9',
        reason: host,
      );
    }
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
