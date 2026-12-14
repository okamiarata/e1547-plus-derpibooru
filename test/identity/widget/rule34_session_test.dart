import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rule34 website session (§211, §351): login on rule34.xxx
/// Account options; Google on r34-react Preferences only
/// syncs preferences. Saved only on the manual check tap.
void main() {
  late AppDatabase database;
  late IdentityClient identities;
  late Identity rule34;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    identities = IdentityClient(database: database);
    rule34 = await identities.add(
      const IdentityRequest(host: 'https://rule34.xxx'),
    );
    await identities.replaceSilently(rule34);
  });

  tearDown(() async {
    identities.dispose();
    await database.close();
  });

  testWidgets('edit section offers Account options sign-in', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<IdentityClient>.value(
        value: identities,
        child: MaterialApp(
          home: Scaffold(body: Rule34WebSessionSection(identity: rule34)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No Rule34 credentials saved yet'), findsOneWidget);
    expect(find.text('Sign in on Rule34 Account options'), findsOneWidget);
  });

  testWidgets('capture page starts on Account options, Preferences shortcut', (
    tester,
  ) async {
    late CookieCapturePage page;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            page = rule34WebSessionCapturePage(context, rule34);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(page.initialUrl, rule34AccountOptionsUrl);
    expect(
      rule34ReactPreferencesUrl,
      'https://kurozenzen.github.io/r34-react/#/preferences',
    );
    expect(page.targetIdentity?.id, rule34.id);
    expect(page.captureAllCookies, isTrue);
    expect(
      page.navigationShortcuts.map((s) => s.url),
      containsAll([rule34ReactPreferencesUrl, rule34AccountOptionsUrl]),
    );
  });

  test('manual save stores user_id, key and own cookies only', () async {
    final bool saved = await saveRule34CredentialsToIdentity(
      client: identities,
      target: rule34,
      credentials: (userId: '42', apiKey: 'abc123XYZ'),
      cookieHeader: 'user_id=42; pass_hash=xyz',
    );
    expect(saved, isTrue);
    final Identity? stored = await identities.storedIdentity(rule34.id);
    expect(stored?.username, '42');
    expect(stored?.headers?[rule34ApiKeyHeader], 'abc123XYZ');
    expect(
      stored?.headers?[HttpHeaders.cookieHeader],
      'user_id=42; pass_hash=xyz',
    );
    expect(stored?.headers?[HttpHeaders.authorizationHeader], isNull);
  });
}
