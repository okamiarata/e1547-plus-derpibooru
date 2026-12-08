import 'package:e1547/settings/widget/about.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Used Sources lists used repos with accent titles', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: AboutUsedSources())),
      ),
    );

    expect(find.text('Used Sources'), findsOneWidget);
    expect(find.text('Original Project'), findsNothing);

    await tester.tap(find.text('Used Sources'));
    await tester.pumpAndSettle();

    for (final UsedSource source in usedSources) {
      expect(find.text(source.name), findsOneWidget);
      expect(find.text(source.role), findsOneWidget);
    }
    // One GitHub link per repo; only e1547 also has a Website.
    expect(find.text('GitHub'), findsNWidgets(usedSources.length));
    expect(find.text('Website'), findsOneWidget);
    expect(find.text('e1547.clynamic.net'), findsOneWidget);

    // The old original-project links are gone.
    for (final String removed in [
      'Discord',
      'Forum',
      'Ko-fi',
      'Email',
      'Playstore',
    ]) {
      expect(find.text(removed), findsNothing);
    }

    // Repo titles use the active accent color.
    final BuildContext context = tester.element(find.text('clragon/e1547'));
    final Text title = tester.widget(find.text('clragon/e1547'));
    expect(title.style?.color, Theme.of(context).colorScheme.primary);
  });

  test('only repos with a real record of use are listed', () {
    expect(usedSources.map((source) => source.github), [
      'clragon/e1547',
      'Ceylo/FurAffinityApp',
      'ModdingFox/OpenFuraffinityClient',
      'FurryCoders/FAAPI',
      'Rehtt/furaffinity_app',
      'FoxxoOwO/FAFeed',
      'mvdicarlo/postybirb',
      'zedeus/nitter',
    ]);
  });
}
