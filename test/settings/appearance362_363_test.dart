import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§362 custom theme JSON round-trips colors/name/icon', () {
    const CustomThemeSpec spec = CustomThemeSpec(
      name: 'Okami night',
      primary: Color(0xFFD32F2F),
      accent: Color(0xFFFF7043),
      background: Color(0xFF120A0A),
      surface: Color(0xFF241414),
      text: Color(0xFFFFF3E0),
      dark: true,
      appName: 'OkamiHoofs',
      iconChoice: 'paw',
    );
    final CustomThemeSpec? decoded = CustomThemeSpec.tryDecode(spec.encode());
    expect(decoded, isNotNull);
    expect(decoded!.name, 'Okami night');
    expect(decoded.primary, spec.primary);
    expect(decoded.accent, spec.accent);
    expect(decoded.background, spec.background);
    expect(decoded.surface, spec.surface);
    expect(decoded.text, spec.text);
    expect(decoded.appName, 'OkamiHoofs');
    expect(decoded.iconChoice, 'paw');
    expect(decoded.data.scaffoldBackgroundColor, spec.background);
    expect(decoded.data.colorScheme.secondary, spec.accent);
  });

  test('§362 invalid theme JSON is refused, hex parses', () {
    expect(CustomThemeSpec.tryDecode('{}'), isNull);
    expect(CustomThemeSpec.tryDecode('not json'), isNull);
    expect(CustomThemeSpec.parseColor('#D32F2F'), const Color(0xFFD32F2F));
    expect(CustomThemeSpec.parseColor('nope'), isNull);
    expect(effectiveAppName('  '), 'FluffyHoofs');
    expect(effectiveAppName(' OkamiHoofs '), 'OkamiHoofs');
    expect(AppIconChoice.fromName('moon'), AppIconChoice.moon);
    expect(AppIconChoice.fromName('bogus'), AppIconChoice.defaultIcon);
    expect(AppIconChoice.custom.androidResource, 'ic_launcher');
  });

  test('§364 session issue: guest/read-only no false alert', () {
    Identity id(String host, String? user, [Map<String, String>? h]) =>
        Identity(id: 1, host: host, username: user, headers: h);
    expect(
      identitySessionIssue(id('https://e621.net', null)),
      IdentitySessionIssue.none,
    );
    expect(
      identitySessionIssue(id('https://booth.pm', null)),
      IdentitySessionIssue.none,
    );
    expect(
      identitySessionIssue(id('https://yerf.metafur.org', 'x')),
      IdentitySessionIssue.none,
    );
    expect(
      identitySessionIssue(id('https://furaffinity.net', null)),
      IdentitySessionIssue.missing,
    );
    expect(
      identitySessionIssue(id('https://furaffinity.net', 'okami')),
      IdentitySessionIssue.missing,
    );
    expect(
      identitySessionIssue(id('https://e621.net', 'okami')),
      IdentitySessionIssue.missing,
    );
    expect(
      identitySessionIssueMessage(id('https://e621.net', 'okami')),
      contains('Sign in'),
    );
  });

  test('§363 source shortcut uri/label/desktop files', () {
    const Identity identity = Identity(
      id: 42,
      host: 'https://e621.net',
      username: 'okamiarata',
      headers: {},
    );
    final Uri uri = sourceShortcutUri(identity);
    expect(
      uri.toString(),
      'fluffyhoof://source/42?host=https%3A%2F%2Fe621.net',
    );
    expect(isSourceShortcutUri(uri), isTrue);
    expect(sourceShortcutIdentityId(uri), 42);
    expect(sourceShortcutLabel(identity), contains('okamiarata'));
    final String desktop = linuxDesktopShortcut(
      label: 'e621 · okamiarata',
      uri: uri,
      executable: '/opt/fluffyhoofs',
      iconPath: '/tmp/e621.png',
    );
    expect(desktop, contains('Name=e621 · okamiarata'));
    expect(desktop, contains('Exec="/opt/fluffyhoofs" "$uri"'));
    expect(desktop, contains('Icon=/tmp/e621.png'));
    expect(
      windowsUrlShortcut(uri: uri, iconPath: r'C:\icon.png'),
      contains('URL=$uri'),
    );
    expect(macWeblocShortcut(uri), contains('<string>$uri</string>'));
  });
}
