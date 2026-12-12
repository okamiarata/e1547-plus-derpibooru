import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Accounts by category (Okami 2026-12-12): Furry, Brony,
/// Commissions / Shop, Characters, General, with NSFW and AI
/// marks under the source in the theme accent.
void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  Identity identity(int id, String host, [String? username]) =>
      Identity(id: id, host: host, username: username, headers: null);

  test('classification and marks', () {
    expect(sourceCategoryForHost('https://e621.net'), SourceCategory.furry);
    expect(
      sourceCategoryForHost('https://derpibooru.org'),
      SourceCategory.brony,
    );
    expect(
      sourceCategoryForHost('https://booth.pm'),
      SourceCategory.commissionsShop,
    );
    expect(
      sourceCategoryForHost('https://artistalley.org'),
      SourceCategory.commissionsShop,
    );
    expect(
      sourceCategoryForHost('https://www.f-list.net'),
      SourceCategory.characters,
    );
    expect(sourceCategoryForHost('https://bsky.app'), SourceCategory.general);
    expect(
      sourceCategoryForHost('https://unknown.example'),
      SourceCategory.general,
    );
    // §108: automatic NSFW only exclusively-NSFW sources;
    // e621/Aryion/yiff.life are Mixed, NSFW only if marked.
    expect(sourceMarksLabel('https://e621.net'), isNull);
    expect(sourceMarksLabel('https://aryion.com'), isNull);
    expect(sourceMarksLabel('https://yiff.life'), isNull);
    expect(sourceMarksLabel('https://e621.net', manualNsfw: true), 'NSFW');
    expect(sourceMarksLabel('https://bsky.app', manualAi: true), 'AI');
    expect(
      sourceMarksLabel('https://bsky.app', manualNsfw: true, manualAi: true),
      'NSFW · AI',
    );
    expect(sourceMarksLabel('https://www.f-list.net'), 'NSFW');
    expect(sourceMarksLabel('https://www.pixiv.net/r18'), 'NSFW');
    expect(sourceMarksLabel('https://tantabus.ai'), 'AI');
    expect(sourceMarksLabel('https://blep.art'), 'AI');
    expect(sourceMarksLabel('https://e926.net'), isNull);
    expect(sourceMarksLabel('https://bsky.app'), isNull);
    expect(sourceDefaultClassLabel('https://e621.net'), 'Mixed');
    expect(sourceDefaultClassLabel('https://aryion.com'), 'Mixed');
    expect(
      sourceDefaultClassLabel('https://e621.net', manualNsfw: true),
      'NSFW · Mixed',
    );
    expect(
      sourceDefaultClassLabel('https://bsky.app', manualAi: true),
      'AI · Mixed',
    );
    expect(sourceDefaultClassLabel('https://www.f-list.net'), 'NSFW');
    expect(sourceDefaultClassLabel('https://www.pixiv.net/r18'), 'NSFW');
    expect(sourceDefaultClassLabel('https://blep.art'), 'AI');
    expect(sourceDefaultClassLabel('https://furaffinity.net'), 'Mixed');
    expect(sourceDefaultClassLabel('https://e926.net'), 'Mixed');
    expect(sourceDefaultClassLabel('https://wilddream.net'), 'Mixed');
    // Known Custom Hosts classify themselves, no picking.
    expect(
      sourceCategoryForHost('https://tailspace.com'),
      SourceCategory.furry,
    );
    expect(sourceCategoryForHost('https://furpic.net'), SourceCategory.furry);
    expect(sourceDefaultClassLabel('https://furpic.net'), 'Mixed');
    // FurTrack is fursuit photos: Furry, not commissions.
    expect(sourceCategoryForHost('https://furtrack.com'), SourceCategory.furry);
    for (final String host in [
      'artistalley.org',
      'furych.com',
      'ych.art',
      'commissions.gg',
      'ych.commishes.com',
      'commiss.io',
      'vgen.co',
      'furforge.com',
    ]) {
      expect(
        sourceCategoryForHost('https://$host'),
        SourceCategory.commissionsShop,
        reason: host,
      );
      expect(sourceDefaultClassLabel('https://$host'), 'Mixed', reason: host);
    }
    expect(sourceDefaultClassLabel('https://unknown.example'), 'Mixed');
  });

  testWidgets('Accounts list groups in order with accent marks', (
    tester,
  ) async {
    const Color accent = Color(0xFFAA0000);
    // Manual marks (§108): e621 NSFW, Bluesky AI.
    await ContentMarks.instance.setElementNsfw(
      ContentMarks.sourceMarkKey('https://e621.net', ai: false),
      true,
    );
    await ContentMarks.instance.setElementNsfw(
      ContentMarks.sourceMarkKey('https://bsky.app', ai: true),
      true,
    );
    addTearDown(() async {
      await ContentMarks.instance.setElementNsfw(
        ContentMarks.sourceMarkKey('https://e621.net', ai: false),
        false,
      );
      await ContentMarks.instance.setElementNsfw(
        ContentMarks.sourceMarkKey('https://bsky.app', ai: true),
        false,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.light(primary: accent)),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountsCategoryList(
              identities: [
                identity(1, 'https://bsky.app', 'okamiarata.bsky.social'),
                identity(2, 'https://www.f-list.net', 'okamiarata'),
                identity(3, 'https://booth.pm'),
                identity(4, 'https://derpibooru.org', 'okamiarata'),
                identity(5, 'https://e621.net', 'okamiarata'),
                identity(6, 'https://tantabus.ai', 'okamiarata'),
                identity(7, 'https://blep.art', 'okamiarata'),
              ],
              tileBuilder: (context, identity) =>
                  ListTile(title: Text(identity.usernameOrAnon)),
            ),
          ),
        ),
      ),
    );

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Furry') < top('Brony'), isTrue);
    expect(top('Brony') < top('Commissions / Shop'), isTrue);
    expect(top('Commissions / Shop') < top('Characters'), isTrue);
    expect(top('Characters') < top('General'), isTrue);
    // Alphabetical sources inside Furry: blep.art before e621.net.
    expect(top('blep.art') < top('e621.net'), isTrue);

    // NSFW under F-List (automatic) and e621 (manual), AI
    // under blep/Tantabus (automatic) and Bluesky (manual),
    // all in the accent color.
    expect(find.text('NSFW'), findsNWidgets(2));
    expect(find.text('AI'), findsNWidgets(3));
    for (final Element element in find.text('NSFW').evaluate()) {
      expect((element.widget as Text).style?.color, accent);
    }
    for (final Element element in find.text('AI').evaluate()) {
      expect((element.widget as Text).style?.color, accent);
    }
    expect(
      top('e621.net') < tester.getTopLeft(find.text('NSFW').first).dy,
      isTrue,
    );
  });

  testWidgets('NSFW off hides F-List/R-18/manual sources (§111)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountsCategoryList(
              hideNsfwSources: true,
              identities: [
                identity(1, 'https://www.f-list.net', 'okamiarata'),
                identity(2, 'https://www.pixiv.net/r18', 'okamiarata'),
                identity(3, 'https://e621.net', 'okamiarata'),
                identity(4, 'https://bsky.app', 'okamiarata.bsky.social'),
              ],
              tileBuilder: (context, identity) =>
                  ListTile(title: Text(identity.usernameOrAnon)),
            ),
          ),
        ),
      ),
    );
    // e621 was manually marked NSFW in the test above and
    // cleaned up; F-List and Pixiv R-18 are exclusive.
    expect(find.text('f-list.net'), findsNothing);
    expect(find.text('Characters'), findsNothing);
    expect(find.text('bsky.app'), findsOneWidget);
    expect(sourceHiddenWhenNsfwOff('https://www.f-list.net'), isTrue);
    expect(sourceHiddenWhenNsfwOff('https://www.pixiv.net/r18'), isTrue);
    expect(sourceHiddenWhenNsfwOff('https://e621.net'), isFalse);
    expect(
      sourceHiddenWhenNsfwOff('https://e621.net', manualNsfw: true),
      isTrue,
    );
  });
}
