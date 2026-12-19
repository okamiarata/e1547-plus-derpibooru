import 'package:e1547/identity/identity.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

/// §673 auth matrix: Hanime has no API (Okami), so no
/// surface may ask for a Hanime API key. Same sweep for
/// every source: API/OAuth/guest only where verified.
void main() {
  group('§673 Hanime no API', () {
    test('guest + web session only, NSFW hidden when off', () {
      expect(sourceGuestAllowed('https://hanime.tv'), isTrue);
      expect(sourceWebsiteSessionOnly('https://hanime.tv'), isTrue);
      expect(sourceOffersApiKeyField('https://hanime.tv'), isFalse);
      expect(sourceHiddenWhenNsfwOff('https://hanime.tv'), isTrue);
    });

    test('Multimedia Hanime presets are none/web, never api', () {
      final hanime = streamingPresets.where(
        (p) => p.kind == StreamingSourceKind.hanime,
      );
      expect(hanime, hasLength(2));
      for (final preset in hanime) {
        expect(preset.authOptions, ['none', 'web']);
        expect(preset.nsfw, isTrue);
      }
    });

    test('Hanime stays out of Submit (read-only, no API)', () {
      final identity = Identity(
        id: 1,
        host: 'https://hanime.tv',
        username: 'someone',
        headers: null,
      );
      expect(isUploadTargetListed(identity), isFalse);
    });
  });

  group('§673 auth matrix sweep', () {
    test('website-session sources offer no API key field', () {
      for (final host in [
        'https://www.pawpalz.us',
        'https://sheezy.art',
        'https://www.tumblr.com',
        'https://www.newgrounds.com',
        'https://furaffinity.net',
        'https://www.pixiv.net',
        'https://www.f-list.net',
        'https://itaku.ee',
      ]) {
        expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      }
      // PawPalz §672 intact: web only, no guest.
      expect(sourceGuestAllowed('https://www.pawpalz.us'), isFalse);
    });

    test('verified API sources keep their key field', () {
      for (final host in [
        'https://e621.net',
        'https://derpibooru.org',
        'https://inkbunny.net',
        'https://www.weasyl.com',
        'https://itch.io',
        // Rule34 only as r34-react credentials.
        'https://rule34.xxx',
      ]) {
        expect(sourceOffersApiKeyField(host), isTrue, reason: host);
      }
      expect(sourceGuestAllowed('https://rule34.xxx'), isFalse);
    });

    test('guest-only/read-only sources offer no API key', () {
      for (final host in [
        'https://yerf.metafur.org',
        'https://anthro.art',
        'https://mangadex.org',
        'https://deviantart.com',
      ]) {
        expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      }
    });

    test('read-only/shop sources stay out of Submit', () {
      Identity id(String host) =>
          Identity(id: 2, host: host, username: 'someone', headers: null);
      for (final host in [
        'https://yerf.metafur.org',
        'https://anthro.art',
        'https://mangadex.org',
        'https://rule34.xxx',
        'https://booth.pm',
        'https://itch.io',
      ]) {
        expect(isUploadTargetListed(id(host)), isFalse, reason: host);
      }
      expect(isUploadTargetListed(id('https://www.pixiv.net')), isTrue);
    });

    test('streaming web presets never offer api-key/pat/oauth', () {
      // §699: Picarto/Twitch/Kick/YouTube keep their
      // verified OAuth/API route and gain the website
      // session beside it; every other web preset stays
      // guest + web only, no invented API.
      const oauthWeb = {
        StreamingSourceKind.picarto,
        StreamingSourceKind.twitch,
        StreamingSourceKind.kick,
        StreamingSourceKind.youtube,
      };
      for (final preset in streamingPresets) {
        if (preset.authOptions.contains('web') &&
            !oauthWeb.contains(preset.kind) &&
            preset.kind != StreamingSourceKind.nextcloud &&
            preset.kind != StreamingSourceKind.webdav &&
            preset.kind != StreamingSourceKind.ampache &&
            preset.kind != StreamingSourceKind.subsonic &&
            preset.kind != StreamingSourceKind.navidrome &&
            preset.kind != StreamingSourceKind.custom &&
            preset.kind != StreamingSourceKind.dev) {
          expect(preset.authOptions, ['none', 'web'], reason: preset.name);
        }
      }
    });
  });
}
