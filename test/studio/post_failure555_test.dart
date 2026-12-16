import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// §555: a post that could not be read in the app (Fluffle
/// Weasyl result refused without the user's own API key)
/// shows its error with "Open in browser alternatively",
/// opening the original post URL — never a silent browser
/// fallback, and never the rejected rule34.xxx variant.
void main() {
  Future<void> show(
    WidgetTester tester, {
    required String url,
    required String message,
    required List<String> launched,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  postFailureSnackBar(
                    context,
                    url: url,
                    message: message,
                    browserLauncher: (u) async => launched.add(u),
                  ),
                ),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Weasyl refusal error offers browser alternative', (
    tester,
  ) async {
    final launched = <String>[];
    await show(
      tester,
      url: 'https://www.weasyl.com/submission/456/meesh',
      message:
          'Could not read that post: Weasyl refused that request: '
          'sign in with your own API key in Edit account '
          '(weasyl.com/control/apikeys), or the content is not public.',
      launched: launched,
    );
    expect(find.textContaining('Weasyl refused'), findsOneWidget);
    expect(find.text('Open in browser alternatively'), findsOneWidget);
    await tester.tap(find.text('Open in browser alternatively'));
    await tester.pump();
    expect(launched, ['https://www.weasyl.com/submission/456/meesh']);
  });

  testWidgets('rule34.xxx is never offered as the fallback', (tester) async {
    final launched = <String>[];
    await show(
      tester,
      url: 'https://rule34.xxx/index.php?page=post&s=view&id=1',
      message: 'Could not read that post.',
      launched: launched,
    );
    expect(find.textContaining('Could not read'), findsOneWidget);
    expect(find.text('Open in browser alternatively'), findsNothing);
    expect(launched, isEmpty);
  });

  testWidgets('action label is translated in Spanish', (tester) async {
    final launched = <String>[];
    await show(
      tester,
      url: 'https://www.furaffinity.net/view/123/',
      message: 'Could not read that post.',
      launched: launched,
      locale: const Locale('es'),
    );
    expect(find.text('Abrir en el navegador como alternativa'), findsOneWidget);
  });
}
