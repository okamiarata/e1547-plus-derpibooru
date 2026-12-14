import 'package:e1547/shared/widget/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§350 compact action fits artist row, icon above label', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Expanded(
                child: Text(
                  'A very long artist name that must fade',
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                ),
              ),
              ActionButton(
                compact: true,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Subscribe'),
                onTap: () {},
              ),
              const SizedBox(
                width: 112,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('#153252950'),
                    Text(
                      'artist-name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final Size compact = tester.getSize(find.byType(ActionButton));
    expect(compact.height, 44);
    expect(compact.width, lessThan(64));
    expect(
      tester.getCenter(find.byIcon(Icons.person_add_alt_1)).dy,
      lessThan(tester.getCenter(find.text('Subscribe')).dy),
    );
  });

  testWidgets('§350 regular action keeps profile size', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActionButton(
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Subscribe'),
            onTap: () {},
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(ActionButton)).height, 60);
  });
}
