import 'package:e1547/shared/data/share.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// §562: "Share original link" did nothing — it carried
/// the whole article body in the share intent, which
/// Android drops when oversized. It now travels as
/// title + sanitized link only.
void main() {
  testWidgets('§562 share original link sends title + link, '
      'never the body', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Share.chooseDocument(
                context,
                title: 'FANBOX post',
                url:
                    'https://www.fanbox.cc/@creator/posts/123'
                    '?token=secret',
                body: 'FULL BODY MARKER ${'x' * 5000}',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Share original link'), findsOneWidget);
    await tester.tap(find.text('Share original link'));
    await tester.pumpAndSettle();

    // Desktop/test path copies to the clipboard; the
    // payload is what Android's share sheet receives.
    expect(copied, isNotNull);
    expect(copied, contains('FANBOX post'));
    expect(copied, contains('https://www.fanbox.cc/@creator/posts/123'));
    expect(copied, isNot(contains('FULL BODY MARKER')));
    expect(copied, isNot(contains('secret')));
  });
}
