import 'package:e1547/identity/identity.dart';
import 'package:e1547/onboarding/onboarding.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// Task 9 (§178): one initial configuration at first launch,
/// also in Settings — interface language (task 14), NSFW
/// on/off, AI sources (blep.art/Tantabus) on/off with the AI
/// tag blacklist on DeviantArt/Bluesky/other sources while
/// AI is off, and Skip leaving no source selected (never a
/// default e926). The onboarding step and Settings share the
/// one [InitialSetupSettings] controls.
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    await identities.activate(env.client.identity.id);
  });

  tearDownAll(() => env.dispose());

  setUp(() {
    env.settings.interfaceLanguage.value = 'en';
    env.settings.hideNsfwPublished.value = false;
    env.settings.aiEnabled.value = true;
    env.settings.onboardingSeen.value = false;
    env.settings.noSourceSelected.value = false;
  });

  tearDown(() {
    nsfwHiddenSwitch.value = false;
    aiHiddenSwitch.value = false;
  });

  test('AI tag blacklist covers DeviantArt/Bluesky spellings', () {
    // DeviantArt local tag, Bluesky hashtags, other sources.
    expect(hasAiTag(['ai_generated']), isTrue);
    expect(hasAiTag(['aiart']), isTrue);
    expect(hasAiTag(['#AIArt']), isTrue);
    expect(hasAiTag(['ai-generated']), isTrue);
    expect(hasAiTag(['AI generated']), isTrue);
    expect(hasAiTag(['generated_by_ai']), isTrue);
    expect(hasAiTag(['ai']), isTrue);
    // Exact canonical match only: no substring false hits.
    expect(hasAiTag(['aim']), isFalse);
    expect(hasAiTag(['said']), isFalse);
    expect(hasAiTag(['wolf', 'landscape']), isFalse);
    // The AI sources are blep.art and Tantabus by default.
    expect(isAiSourceHost('https://blep.art'), isTrue);
    expect(isAiSourceHost('https://tantabus.ai'), isTrue);
    expect(isAiSourceHost('https://e926.net'), isFalse);
  });

  test('AI off hides AI-tagged posts on any source', () {
    final PostFilter filter = PostFilter(env.client);
    addTearDown(filter.dispose);
    final Post aiPost = samplePost(
      tags: const {
        'general': ['aiart'],
      },
    );
    final Post plainPost = samplePost(
      id: 2,
      tags: const {
        'general': ['wolf'],
      },
    );
    env.settings.aiEnabled.value = false;
    expect(aiHiddenSwitch.value, isTrue);
    expect(filter.aiHidden(aiPost), isTrue);
    expect(filter.denies(aiPost), isTrue);
    expect(filter.aiHidden(plainPost), isFalse);
    env.settings.aiEnabled.value = true;
    expect(filter.aiHidden(aiPost), isFalse);
  });

  testWidgets('shared controls write language/NSFW/AI live', (tester) async {
    await tester.pumpWidget(
      Provider<Settings>.value(
        value: env.settings,
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [InitialSetupSettings(settings: env.settings)],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('AI sources and tags'), findsOneWidget);
    expect(find.textContaining('blep.art, Tantabus'), findsOneWidget);
    // Custom hosts stay in Sources, not duplicated here.
    expect(find.text('Enable custom hosts'), findsNothing);
    expect(find.byType(Switch), findsNWidgets(2));

    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect(env.settings.normalizedInterfaceLanguage, 'es');
    expect(find.text('Idioma'), findsOneWidget);
    expect(find.text('Fuentes y tags IA'), findsOneWidget);

    // NSFW off, AI off: same Settings values everywhere.
    await tester.tap(find.byType(Switch).first);
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(env.settings.hideNsfwPublished.value, isTrue);
    expect(nsfwHiddenSwitch.value, isTrue);
    expect(env.settings.aiEnabled.value, isFalse);
    expect(aiHiddenSwitch.value, isTrue);
    expect(find.textContaining('DeviantArt, Bluesky'), findsOneWidget);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('interfaceLanguage'), 'es');
    expect(prefs.getBool('hideNsfwPublished'), isTrue);
    expect(prefs.getBool('aiEnabled'), isFalse);
  });

  testWidgets('onboarding: setup step, Skip keeps choices, no source', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        const OnboardingGate(child: Text('home-page')),
        providers: [
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('home-page'), findsNothing);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Initial setup'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('AI sources and tags'), findsOneWidget);
    expect(
      find.textContaining('Skip leaves no source selected'),
      findsOneWidget,
    );

    // Turn AI off here, then Skip: choices stay, no source
    // is selected (no default e926), onboarding is done.
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('home-page'), findsOneWidget);
    expect(env.settings.onboardingSeen.value, isTrue);
    expect(env.settings.noSourceSelected.value, isTrue);
    expect(env.settings.aiEnabled.value, isFalse);
  });
}
