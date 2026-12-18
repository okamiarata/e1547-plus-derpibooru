import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §686 (Okami 2026-12-18): the r34-react page was the demo;
/// the published site is kurosearch.com, whose Account page
/// takes the user's own `&api_key=...&user_id=...` pair for
/// the official Rule34 API — the same direct-API route
/// FluffyHoofs uses, no borrowed backend. Sign-in migrates
/// there; the demo and rule34.xxx are never opened/read;
/// the §681 manual validated form stays.
void main() {
  test('§686 sign-in is Kurosearch Account, never demo/xxx', () {
    expect(rule34KurosearchUrl, 'https://kurosearch.com/');
    expect(
      rule34KurosearchAccountUrl,
      'https://kurosearch.com/account#api-key',
    );
    expect(rule34LoginUrl, rule34KurosearchAccountUrl);
    expect(
      isRule34CapturePageUrl(Uri.parse(rule34KurosearchAccountUrl)),
      isTrue,
    );
    expect(
      isRule34CapturePageUrl(Uri.parse('https://www.kurosearch.com/account')),
      isTrue,
    );
    expect(
      isRule34CapturePageUrl(
        Uri.parse('https://kurozenzen.github.io/r34-react/#/preferences'),
      ),
      isFalse,
    );
    expect(
      isRule34CapturePageUrl(Uri.parse('https://rule34.xxx/index.php')),
      isFalse,
    );
    expect(
      parseRule34CredentialsFromPage(
        'api_key=abc123XYZ\nuser_id=42',
        pageUrl: 'https://kurozenzen.github.io/r34-react/#/preferences',
      ),
      isNull,
    );
    expect(
      parseRule34CredentialsFromPage(
        '&api_key=abc123XYZ&user_id=42',
        pageUrl: rule34KurosearchAccountUrl,
      )?.userId,
      '42',
    );
  });

  test('§686 preset/display/dedupe name Kurosearch only', () {
    final SourcePreset preset = sourcePresets.singleWhere(
      (preset) => preset.name == 'Rule34 (Kurosearch)',
    );
    expect(preset.isRule34, isTrue);
    expect(sourcePresets.where((p) => p.name.contains('r34-react')), isEmpty);
    expect(linkToDisplay('https://rule34.xxx'), 'kurosearch.com');
    expect(linkToDisplay('https://api.rule34.xxx'), 'kurosearch.com');
    Identity identity(String host) => Identity(
      id: host.hashCode,
      host: host,
      username: 'okami',
      headers: null,
    );
    // Kurosearch-frontend and legacy demo rows dedupe away
    // next to the credentialed preset identity.
    final List<Identity> deduped = dedupeRule34Identities([
      identity('https://rule34.xxx'),
      identity('https://kurosearch.com'),
      identity('https://kurozenzen.github.io/r34-react'),
    ]);
    expect(deduped.length, 1);
    expect(isNsfwClassifiedSourceHost('https://kurosearch.com'), isTrue);
  });

  test('§686 manual pair form stays (§681)', () {
    expect(
      rule34ManualCredentials(userId: '42', apiKey: 'abc123XYZ')?.userId,
      '42',
    );
    expect(
      rule34ManualCredentials(
        userId: '',
        apiKey: '&api_key=abc123XYZ&user_id=42',
      )?.apiKey,
      'abc123XYZ',
    );
    expect(rule34ManualCredentials(userId: '', apiKey: ''), isNull);
    expect(rule34GuestExplanation, contains('Kurosearch Account'));
    expect(rule34GuestExplanation, isNot(contains('r34-react')));
  });
}
