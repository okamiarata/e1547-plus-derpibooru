import 'package:drift/native.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/nsfw_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('§395 NSFW off: gate and section hide silently, '
      'no Activate notice', (tester) async {
    nsfwHiddenSwitch.value = true;
    addTearDown(() => nsfwHiddenSwitch.value = false);
    late bool passed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => passed = await passNsfwGate(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(passed, isFalse);
    expect(find.text('Activate NSFW'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);

    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Settings>.value(value: settings),
          NavigationProvider(destinations: const []),
        ],
        child: const MaterialApp(home: NsfwSectionPage(mode: 'Creator')),
      ),
    );
    await tester.pump();
    expect(find.textContaining('NSFW is off'), findsNothing);
    expect(find.text('Activate NSFW'), findsNothing);
  });

  testWidgets('§395 sign-in error carries Sign in button '
      'for that source', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    final IdentityClient identities = IdentityClient(database: sqlite);
    await tester.runAsync(() async {
      final Identity identity = await identities.add(
        const IdentityRequest(host: 'https://e926.net'),
      );
      await identities.activate(identity.id);
    });
    final Settings settings = Settings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      MaterialApp(
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ],
          child: const Scaffold(
            body: LoadingPage(
              isEmpty: true,
              isError: true,
              onError: Text('Pixiv bookmarks need sign-in.'),
              onRetry: null,
              child: _empty,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pixiv bookmarks need sign-in.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(sessionErrorNeedsSignIn('Took too long to answer.'), isFalse);
  });
}

Widget _empty(BuildContext context) => const SizedBox.shrink();
