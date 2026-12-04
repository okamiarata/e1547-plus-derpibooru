import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  testWidgets(
    'a skeleton page handles its back button and blocks its actions',
    (tester) async {
      int backs = 0;
      int actions = 0;
      // DefaultAppBar reads Settings.drawerMode (round 24: the
      // IdentitySwitcher is hidden outside viewer mode).
      SharedPreferences.setMockInitialValues({});
      final settings = await Settings.getInstance();
      await tester.pumpWidget(
        MaterialApp(
          home: Provider<Settings>.value(
            value: settings,
            child: Skeletonizer(
              ignorePointers: false,
              child: Scaffold(
                appBar: DefaultAppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => backs++,
                  ),
                  title: const Text('title'),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => actions++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.tap(find.byIcon(Icons.info_outline), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));

      expect(backs, 1);
      expect(actions, 0);
    },
  );
}
