import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// F-List website session on a non-active identity
/// (2026-12-08): F-List lives in Characters/Fiction and is
/// never the active Gallery source, so Edit account must
/// offer "Sign in on the website" directly and the capture
/// must save into that identity — never demand activating
/// it first, and never write into the active identity.
void main() {
  late AppDatabase database;
  late IdentityClient identities;
  late Identity active;
  late Identity fList;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    identities = IdentityClient(database: database);
    active = await identities.add(
      const IdentityRequest(host: 'https://e621.net', username: null),
    );
    fList = await identities.add(
      const IdentityRequest(
        host: 'https://www.f-list.net',
        username: 'okamiarata',
      ),
    );
    // Sets the active identity without the drift watch
    // subscription activate() opens (see availability_test).
    await identities.replaceSilently(active);
  });

  tearDown(() async {
    identities.dispose();
    await database.close();
  });

  Widget section(Identity identity) =>
      ChangeNotifierProvider<IdentityClient>.value(
        value: identities,
        child: MaterialApp(
          home: Scaffold(body: CustomHostWebSessionSection(identity: identity)),
        ),
      );

  testWidgets('non-active F-List identity offers website sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(section(fList));
    await tester.pump();

    expect(find.text('No website session connected'), findsOneWidget);
    expect(find.text('Sign in on the website'), findsOneWidget);
    expect(find.textContaining('Activate this account'), findsNothing);
    // Offering the button must not activate the identity.
    expect(identities.identity.id, active.id);
  });

  testWidgets('status refreshes from storage, not the snapshot', (
    tester,
  ) async {
    // The stored row gains a session after the Edit page's
    // snapshot was taken (the capture just saved it).
    await identities.replace(
      fList.copyWith(
        headers: {HttpHeaders.cookieHeader: 'warning=1; account=abc'},
      ),
    );
    await tester.pumpWidget(section(fList));
    await tester.pumpAndSettle();

    expect(find.text('Website session connected'), findsOneWidget);
    expect(find.text('Reconnect website session'), findsOneWidget);
    expect(identities.identity.id, active.id);
  });

  testWidgets('guest F-List identity gets no sign-in button', (tester) async {
    final Identity guest = await identities.add(
      const IdentityRequest(host: 'https://f-list.net', username: null),
    );
    await tester.pumpWidget(section(guest));
    await tester.pump();

    expect(find.text('Guest — public content only'), findsOneWidget);
    expect(find.text('Sign in on the website'), findsNothing);
  });

  testWidgets('capture page targets the F-List identity', (tester) async {
    late CookieCapturePage page;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            page = fListWebSessionCapturePage(context, fList);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(page.targetIdentity?.id, fList.id);
    expect(page.initialUrl, 'https://www.f-list.net/');
    expect(page.expectedUsername, 'okamiarata');
    // Cookies are harvested only from f-list.net origins.
    expect(
      captureUrlsForHost(
        'https://www.f-list.net',
        currentUrl: 'https://example.com/oauth',
      ),
      ['https://f-list.net', 'https://www.f-list.net'],
    );
  });

  test('captured cookies save only into the target identity', () async {
    // A header stored after the snapshot must survive the save.
    await identities.replace(fList.copyWith(headers: const {'x-keep': 'yes'}));

    final bool saved = await saveCapturedCookiesToIdentity(
      client: identities,
      target: fList,
      cookies: [Cookie('warning', '1'), Cookie('account', 'abc')],
      captureAllCookies: true,
    );

    expect(saved, isTrue);
    final Identity? stored = await identities.storedIdentity(fList.id);
    expect(
      stored?.headers?[HttpHeaders.cookieHeader],
      'warning=1; account=abc',
    );
    expect(stored?.headers?['x-keep'], 'yes');
    // The active Gallery identity is untouched and still active.
    final Identity? storedActive = await identities.storedIdentity(active.id);
    expect(storedActive?.headers?[HttpHeaders.cookieHeader], isNull);
    expect(identities.identity.id, active.id);
    // Non-active save must not rebuild the Gallery client.
    expect(identities.sessionRevision, 0);
  });

  test('reconnecting the active identity bumps session revision', () async {
    // Same cookies as stored: identity compares equal, so only
    // the revision forces Home/pools to refresh (Tailspace
    // reconnect evidence 2026-12-10: Home stayed "No posts"
    // until manual reload).
    await identities.replace(
      active.copyWith(headers: {HttpHeaders.cookieHeader: 'session=abc'}),
    );
    await identities.replaceSilently(
      active.copyWith(headers: {HttpHeaders.cookieHeader: 'session=abc'}),
    );
    final bool saved = await saveCapturedCookiesToIdentity(
      client: identities,
      target: active,
      cookies: [Cookie('session', 'abc')],
      captureAllCookies: true,
    );
    expect(saved, isTrue);
    expect(identities.sessionRevision, 1);
  });

  test('a deleted target saves nothing instead of using the active', () async {
    await identities.remove(fList);

    final bool saved = await saveCapturedCookiesToIdentity(
      client: identities,
      target: fList,
      cookies: [Cookie('session', 'abc')],
      captureAllCookies: true,
    );

    expect(saved, isFalse);
    final Identity? storedActive = await identities.storedIdentity(active.id);
    expect(storedActive?.headers?[HttpHeaders.cookieHeader], isNull);
  });

  testWidgets('age-warning cookie alone is not a session', (tester) async {
    await identities.replace(
      fList.copyWith(headers: {HttpHeaders.cookieHeader: 'warning=1'}),
    );
    await tester.pumpWidget(section(fList));
    await tester.pumpAndSettle();

    expect(find.text('No website session connected'), findsOneWidget);
  });
}
