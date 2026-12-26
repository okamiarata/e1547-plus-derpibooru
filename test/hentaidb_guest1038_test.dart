import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1038 HentaiDB guest only, no invented auth', () {
    for (final String host in [
      'https://hentaidb.xyz',
      'hentaidb.xyz',
      'https://www.hentaidb.xyz',
    ]) {
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceGuestAllowed(host), isTrue, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
      expect(sourceWebsiteSessionOnly(host), isFalse, reason: host);
    }
  });

  test('§1038 guest-only sisters, sign-in sources untouched', () {
    for (final String host in [
      'https://yerf.metafur.org',
      'https://anthro.art',
      'https://db.fursuit.me',
      'https://furpic.net',
      'https://iwiftp.yerf.org',
    ]) {
      expect(sourceGuestOnly(host), isTrue, reason: host);
      expect(sourceOffersApiKeyField(host), isFalse, reason: host);
      expect(sourceOffersWebSession(host), isFalse, reason: host);
    }
    // Sisters with a real sign-in keep it.
    for (final String host in [
      'https://nhentai.net',
      'https://myhentaigallery.com',
      'https://mymangagallery.com',
      'https://e621.net',
    ]) {
      expect(sourceGuestOnly(host), isFalse, reason: host);
    }
    expect(sourceOffersWebSession('https://nhentai.net'), isTrue);
    expect(sourceOffersApiKeyField('https://e621.net'), isTrue);
  });

  test('§1038 form/loading/status wired through the helper', () {
    final String form = File(
      'lib/identity/widget/form.dart',
    ).readAsStringSync();
    final String loading = File(
      'lib/identity/widget/loading.dart',
    ).readAsStringSync();
    final String status = File(
      'lib/identity/data/status.dart',
    ).readAsStringSync();
    // Starts on Guest even with a stale stored username,
    // hides Sign in, and says guest-only in the form.
    expect(form, contains('sourceGuestOnly(hostController.text)'));
    expect(form, contains('!sourceGuestOnly(hostController.text)'));
    expect(form, contains('_HentaiDbAddInfoCard'));
    expect(form, contains('HentaiDB is guest-only in the app'));
    // Saving clears username/auth/session instead of
    // falling into API-key recovery.
    expect(loading, contains('sourceGuestOnly(host)'));
    expect(status, contains('sourceGuestOnly(identity.host)'));
  });
}
