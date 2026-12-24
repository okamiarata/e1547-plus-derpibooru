import 'dart:io';

import 'package:e1547/identity/widget/desktop_session.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§969 confirmador en app opaco hasta detectar', (tester) async {
    var saves = 0;
    Widget bar(bool ready) => MaterialApp(
      home: Scaffold(
        body: DesktopSessionConfirmBar(
          ready: ready,
          saving: false,
          onConfirm: () => saves++,
          onCancel: () {},
          onShowSignIn: null,
        ),
      ),
    );
    await tester.pumpWidget(bar(false));
    final FilledButton off = tester.widget(find.byType(FilledButton));
    expect(off.onPressed, isNull);
    expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
    await tester.pumpWidget(bar(true));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(saves, 1);
  });

  test('§969 sin dependencia inline sin decisión §927', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('flutter_inappwebview')));
    final String source = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    expect(source, contains('DesktopSessionConfirmBar('));
    expect(source, contains('Nothing is saved until you tap Confirm'));
  });

  test('§969 AnimeOnsen verified Watch List enciende Confirm', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {'session': 'x'},
        pageHtml: 'Account verified Watch List Logout',
        pageUrl: 'https://www.animeonsen.xyz/account',
        host: 'www.animeonsen.xyz',
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {},
        pageHtml: 'Sign in',
        pageUrl: 'https://www.animeonsen.xyz/login',
        host: 'www.animeonsen.xyz',
      ),
      isFalse,
    );
    final String src = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(src, contains("Logger('SessionDetect')"));
    expect(src, contains('outcome='));
  });
}
