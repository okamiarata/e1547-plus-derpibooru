import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1253 (Okami 2026-12-30 19:16–19:17 CST, PC build
/// §1222–§1250): sign-in was re-offered every so often although
/// the account was saved in the web-session window. The probe
/// asked the apex (redirect drops Cookie), desktop capture
/// scored apex exact over canonical www and dropped the live
/// www clearance, and the WebView sync never copied a rotated
/// a+b pair into stored reading.
void main() {
  WebviewCookie cookie(String name, String value, String domain) =>
      WebviewCookie(
        name: name,
        value: value,
        domain: domain,
        path: '/',
        expires: null,
        secure: true,
        httpOnly: true,
        sessionOnly: false,
      );

  test('canonical base is www, never apex', () {
    expect(
      furAffinityCanonicalBase('https://furaffinity.net'),
      'https://www.furaffinity.net',
    );
    expect(
      furAffinityCanonicalBase('https://www.furaffinity.net'),
      'https://www.furaffinity.net',
    );
  });

  test('desktop capture keeps live www pair and clearance', () {
    final Map<String, String> selected = selectDesktopSessionCookies([
      cookie('a', 'stale-a', 'furaffinity.net'),
      cookie('b', 'stale-b', 'furaffinity.net'),
      cookie('a', 'live-a', 'www.furaffinity.net'),
      cookie('b', 'live-b', 'www.furaffinity.net'),
      cookie('cf_clearance', 'live-clearance', 'www.furaffinity.net'),
    ], identityHost: 'https://furaffinity.net');
    expect(selected['a'], 'live-a');
    expect(selected['b'], 'live-b');
    expect(selected['cf_clearance'], 'live-clearance');
  });

  test('live pair syncs, lone anonymous b never does', () {
    expect(
      mergeFurAffinityWebViewCookies(
        existing: 'a=old-a; b=old-b; cf_clearance=old',
        live: {'a': 'live-a', 'b': 'live-b'},
      ),
      'a=live-a; b=live-b; cf_clearance=old',
    );
    expect(
      mergeFurAffinityWebViewCookies(
        existing: 'a=old-a; b=old-b',
        live: {'b': 'anonymous-mint'},
      ),
      isNull,
    );
  });

  test('strong signed nav proves login without named user text', () {
    const String html =
        '<a href="/controls/">Settings</a>'
        '<a href="/logout/">Logout</a>'
        '<a href="/user/tester/"><img></a>';
    expect(furAffinityCapturePageProvesLogin(html), isTrue);
    const String guest =
        '<a href="/login/">Log in</a><a href="/user/tester/">tester</a>';
    expect(furAffinityCapturePageProvesLogin(guest), isFalse);
  });

  test('probe, account, hidden and submit legs read www', () {
    final String account = File(
      'lib/account/data/client.dart',
    ).readAsStringSync();
    expect(account, contains("'\${furAffinityCanonicalBase(identity.host)}/'"));
    expect(account, isNot(contains("dio.get(\n          '/',")));
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('furAffinityCapturePageProvesLogin(data)'));
    final String upload = File(
      'lib/upload/data/client.dart',
    ).readAsStringSync();
    expect(upload, contains("'\$faBase/submit/'"));
    final String user = File('lib/user/data/client.dart').readAsStringSync();
    expect(user, contains("'\$_furAffinityBase/user/\$name/'"));
  });
}
