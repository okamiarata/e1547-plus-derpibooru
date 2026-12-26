import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1042 VerComicsPorno/VerMangaPorno guest only, no sign-in', () {
    for (final String host in [
      'https://vercomicsporno.com',
      'vercomicsporno.com',
      'https://www.vercomicsporno.com',
      'https://vermangasporno.com',
      'vermangasporno.com',
      'https://www.vermangasporno.com',
    ]) {
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceGuestAllowed(host), isTrue, reason: host);
      expect(sourceWebsiteSessionOnly(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      // Still Manga/Series presets, NSFW always.
      expect(isMangaSeriesSource(host), isTrue, reason: host);
    }
    expect(
      sourcePresetForHost('https://vercomicsporno.com')?.name,
      'VerComicsPorno',
    );
    expect(
      sourcePresetForHost('https://vermangasporno.com')?.name,
      'VerMangaPorno',
    );
  });

  test('§1042 sisters with a real sign-in keep it', () {
    for (final String host in [
      'https://nhentai.net',
      'https://myhentaigallery.com',
      'https://mymangagallery.com',
      'https://tmohentai.app',
      'https://comix.ws',
      'https://e621.net',
    ]) {
      expect(sourceGuestOnly(host), isFalse, reason: host);
    }
    expect(sourceOffersWebSession('https://nhentai.net'), isTrue);
    expect(sourceWebsiteSessionOnly('https://myhentaigallery.com'), isTrue);
    // HentaiDB stays guest-only beside them (§1038).
    expect(sourceGuestOnly('https://hentaidb.xyz'), isTrue);
  });

  test('§1042 form/loading/status/capture wired, heart hidden', () {
    final String form = File(
      'lib/identity/widget/form.dart',
    ).readAsStringSync();
    final String loading = File(
      'lib/identity/widget/loading.dart',
    ).readAsStringSync();
    final String status = File(
      'lib/identity/data/status.dart',
    ).readAsStringSync();
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    final String desktop = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    final String likes = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    // Starts on Guest, hides Sign in, says guest-only.
    expect(form, contains('sourceGuestOnly(hostController.text)'));
    expect(form, contains('!sourceGuestOnly(hostController.text)'));
    expect(form, contains('_VerGuestAddInfoCard'));
    expect(form, contains('the site has no sign-in'));
    // Saving clears username/auth/session; status ok.
    expect(loading, contains('sourceGuestOnly(host)'));
    expect(status, contains('sourceGuestOnly(identity.host)'));
    // No session capture invented for a sign-in-less site.
    expect(cookie, isNot(contains('isVerComicsPornoHost(')));
    expect(cookie, isNot(contains('isVerMangaPornoHost(')));
    expect(desktop, isNot(contains('isVerComicsPornoHost(')));
    expect(desktop, isNot(contains('isVerMangaPornoHost(')));
    // No local like: heart stays hidden, Bookmarks save.
    expect(likes, contains('!isVerComicsPornoHost(host)'));
    expect(likes, contains('!isVerMangaPornoHost(host)'));
  });
}
