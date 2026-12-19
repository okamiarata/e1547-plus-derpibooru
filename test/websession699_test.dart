import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §699 (Okami 2026-12-18): a source that cannot sign
/// in with a direct username+password typed in the app
/// must offer the embedded website session wherever the
/// site itself has a sign-in. No invented API.
void main() {
  group('§699 Gallery matrix', () {
    test('API-key/OAuth sources offer web session', () {
      for (final host in [
        'https://e621.net',
        'https://e926.net',
        'https://blep.art',
        'https://derpibooru.org',
        'https://tantabus.ai',
        'https://inkbunny.net',
        'https://www.weasyl.com',
        'https://itch.io',
        'https://vcl.yerf.org',
        'https://deviantart.com',
        'https://sofurry.com',
        'https://rule34.xxx',
        'https://furaffinity.net',
        'https://www.pixiv.net',
        'https://fanbox.cc',
        'https://booth.pm',
        'https://hanime.tv',
        'https://pawchive.pw',
        'https://www.newgrounds.com',
        'https://picarto.tv',
      ]) {
        expect(sourceOffersWebSession(host), isTrue, reason: host);
      }
    });

    test('every Gallery preset offers web or is exempt', () {
      const exempt = {
        // No account at all.
        'https://yerf.metafur.org',
        'https://iwiftp.yerf.org',
        'https://anthro.art',
        // Direct identifier + app password in the app.
        'https://bsky.app',
      };
      for (final preset in sourcePresets) {
        if (exempt.contains(preset.host)) {
          expect(
            sourceOffersWebSession(preset.host),
            isFalse,
            reason: preset.name,
          );
        } else {
          expect(
            sourceOffersWebSession(preset.host),
            isTrue,
            reason: preset.name,
          );
        }
      }
    });

    test('Add/Edit surfaces wire Danbooru and FANBOX', () {
      final identity = File(
        'lib/identity/widget/identity.dart',
      ).readAsStringSync();
      expect(identity, contains('isDanbooruUploadHost(target.host)'));
      expect(identity, contains("service: 'fanbox'"));
      expect(identity, contains('isFanboxHost(editedIdentity.host)'));
      final cookie = File('lib/account/widget/cookie.dart').readAsStringSync();
      expect(cookie, contains('isDanbooruUploadHost(host)'));
    });
  });

  group('§699 Multimedia matrix', () {
    test('no-direct-password presets offer web', () {
      for (final kind in [
        StreamingSourceKind.picarto,
        StreamingSourceKind.twitch,
        StreamingSourceKind.kick,
        StreamingSourceKind.youtube,
        StreamingSourceKind.tiktok,
        StreamingSourceKind.dailymotion,
        StreamingSourceKind.okru,
        StreamingSourceKind.odysee,
        StreamingSourceKind.bilibili,
        StreamingSourceKind.vimeo,
        StreamingSourceKind.soundcloud,
        StreamingSourceKind.bandcamp,
        StreamingSourceKind.hanime,
        StreamingSourceKind.anikoto,
      ]) {
        final presets = streamingPresets.where((p) => p.kind == kind);
        expect(presets, isNotEmpty, reason: '$kind');
        for (final preset in presets) {
          expect(
            streamingPresetOffersWebSession(preset),
            isTrue,
            reason: preset.name,
          );
        }
      }
    });

    test('own-server and guest-only kinds stay exempt', () {
      for (final kind in [
        StreamingSourceKind.jellyfin,
        StreamingSourceKind.ftp,
        StreamingSourceKind.radio,
        StreamingSourceKind.podcastRss,
        StreamingSourceKind.anivexa,
        StreamingSourceKind.lustpress,
      ]) {
        for (final preset in streamingPresets.where((p) => p.kind == kind)) {
          expect(
            streamingPresetOffersWebSession(preset),
            isFalse,
            reason: preset.name,
          );
        }
      }
    });

    test('web target resolves, own server does not', () {
      const twitch = StreamingSource(
        name: 'Twitch',
        kind: StreamingSourceKind.twitch,
        baseUrl: 'https://www.twitch.tv/directory',
      );
      expect(
        streamingWebSessionTarget(twitch)?.url,
        'https://www.twitch.tv/directory',
      );
      const jellyfin = StreamingSource(
        name: 'Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://jellyfin.example.com',
      );
      expect(streamingWebSessionTarget(jellyfin), isNull);
    });

    test('cookie secret never rides as token', () {
      const web = StreamingSource(
        name: 'Twitch',
        kind: StreamingSourceKind.twitch,
        baseUrl: 'https://www.twitch.tv',
        secret: 'auth-token=abc; session=def',
        authKind: 'web',
      );
      expect(streamingTokenSecret(web), '');
      expect(streamingCanFollowCreator(web), isFalse);
      const oauth = StreamingSource(
        name: 'Twitch',
        kind: StreamingSourceKind.twitch,
        baseUrl: 'https://www.twitch.tv',
        secret: 'token123',
        authKind: 'oauth',
      );
      expect(streamingTokenSecret(oauth), 'token123');
      expect(streamingCanFollowCreator(oauth), isTrue);
    });

    test('Add/Manage use the generic capture page', () {
      final widget = File(
        'lib/studio/widget/streaming_sources.dart',
      ).readAsStringSync();
      expect(widget, contains('class StreamingWebSessionPage'));
      expect(widget, contains('streamingWebSessionTarget(source)'));
      expect(widget, contains('class KickWebSessionPage'));
    });
  });
}
