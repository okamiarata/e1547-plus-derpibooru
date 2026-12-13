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
    // §119: two checkboxes per source. Defaults: NSFW on
    // only F-List/Pixiv R-18, AI on only blep/Tantabus,
    // neither elsewhere. Label: neither Mixed, one on
    // NSFW/AI · Mixed, both on NSFW · AI with no Mixed.
    expect(sourceMarksLabel('https://e621.net'), 'Mixed');
    expect(sourceMarksLabel('https://aryion.com'), 'Mixed');
    expect(sourceMarksLabel('https://yiff.life'), 'Mixed');
    expect(sourceMarksLabel('https://e621.net', nsfw: true), 'NSFW · Mixed');
    expect(sourceMarksLabel('https://bsky.app', ai: true), 'AI · Mixed');
    expect(
      sourceMarksLabel('https://bsky.app', nsfw: true, ai: true),
      'NSFW · AI',
    );
    expect(sourceMarksLabel('https://www.f-list.net'), 'NSFW · Mixed');
    expect(sourceMarksLabel('https://www.pixiv.net/r18'), 'NSFW · Mixed');
    expect(sourceMarksLabel('https://tantabus.ai'), 'AI · Mixed');
    expect(sourceMarksLabel('https://blep.art'), 'AI · Mixed');
    expect(sourceMarksLabel('https://e926.net'), 'Mixed');
    expect(sourceMarksLabel('https://bsky.app'), 'Mixed');
    expect(sourceDefaultClassLabel('https://e621.net'), 'Mixed');
    expect(sourceDefaultClassLabel('https://aryion.com'), 'Mixed');
    expect(
      sourceDefaultClassLabel('https://e621.net', nsfw: true),
      'NSFW · Mixed',
    );
    expect(sourceDefaultClassLabel('https://bsky.app', ai: true), 'AI · Mixed');
    expect(sourceDefaultClassLabel('https://www.f-list.net'), 'NSFW · Mixed');
    expect(
      sourceDefaultClassLabel('https://www.pixiv.net/r18'),
      'NSFW · Mixed',
    );
    expect(sourceDefaultClassLabel('https://blep.art'), 'AI · Mixed');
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

    // NSFW · Mixed under F-List (automatic) and e621
    // (manual), AI · Mixed under blep/Tantabus (automatic)
    // and Bluesky (manual), all in the accent color (§118:
    // they also carry AI mixed with artworks).
    expect(find.text('NSFW · Mixed'), findsNWidgets(2));
    expect(find.text('AI · Mixed'), findsNWidgets(3));
    // Booth and Derpibooru: neither checkbox, plain Mixed.
    expect(find.text('Mixed'), findsNWidgets(2));
    for (final Element element in find.text('NSFW · Mixed').evaluate()) {
      expect((element.widget as Text).style?.color, accent);
    }
    for (final Element element in find.text('AI · Mixed').evaluate()) {
      expect((element.widget as Text).style?.color, accent);
    }
    expect(
      top('e621.net') < tester.getTopLeft(find.text('NSFW · Mixed').first).dy,
      isTrue,
    );
  });

  // §129: Okami's Accounts screenshot (APK 48993207051)
  // showed the Furry hosts with no label at all except
  // blep.art's bare AI. Every host carries its §119 label
  // under it in the accent: plain Mixed, blep AI · Mixed.
  testWidgets('Accounts Furry hosts all carry their label (§129)', (
    tester,
  ) async {
    const Color accent = Color(0xFFAA0000);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.light(primary: accent)),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountsCategoryList(
              identities: [
                identity(1, 'https://anthro.art'),
                identity(2, 'https://blep.art', 'okamiarata'),
                identity(3, 'https://e621.net', 'okamiarata'),
                identity(4, 'https://e926.net', 'okamiarata'),
                identity(5, 'https://furaffinity.net', 'creepygamertip'),
                identity(6, 'https://furbooru.org'),
                identity(7, 'https://sofurry.com', 'okamiarata'),
                identity(8, 'https://tailspace.com', 'okamiarata'),
                identity(9, 'https://wilddream.net', 'okamiarata'),
              ],
              tileBuilder: (context, identity) =>
                  ListTile(title: Text(identity.usernameOrAnon)),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Mixed'), findsNWidgets(8));
    expect(find.text('AI · Mixed'), findsOneWidget);
    expect(find.text('AI'), findsNothing);
    for (final String label in ['Mixed', 'AI · Mixed']) {
      for (final Element element in find.text(label).evaluate()) {
        expect((element.widget as Text).style?.color, accent);
      }
    }
    // Label sits under its host: anthro.art, then Mixed.
    expect(
      tester.getTopLeft(find.text('anthro.art')).dy <
          tester.getTopLeft(find.text('Mixed').first).dy,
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
  });

  test('checkbox overrides switch either box against its default', () async {
    Future<void> clear(String host) async {
      for (final bool ai in [false, true]) {
        await ContentMarks.instance.setElementNsfw(
          ContentMarks.sourceMarkKey(host, ai: ai),
          false,
        );
        await ContentMarks.instance.setElementNsfw(
          ContentMarks.sourceUnmarkKey(host, ai: ai),
          false,
        );
      }
    }

    addTearDown(() async {
      await clear('https://www.f-list.net');
      await clear('https://blep.art');
      await clear('https://bsky.app');
    });
    // Default-on NSFW unchecked by hand: plain Mixed, and
    // no longer hidden while the NSFW switch is off.
    await ContentMarks.instance.setSourceMark(
      'https://www.f-list.net',
      ai: false,
      marked: false,
    );
    expect(sourceNsfwChecked('https://www.f-list.net'), isFalse);
    expect(sourceMarksLabel('https://www.f-list.net'), 'Mixed');
    expect(sourceHiddenWhenNsfwOff('https://www.f-list.net'), isFalse);
    // Default-on AI unchecked, NSFW checked instead.
    await ContentMarks.instance.setSourceMark(
      'https://blep.art',
      ai: true,
      marked: false,
    );
    await ContentMarks.instance.setSourceMark(
      'https://blep.art',
      ai: false,
      marked: true,
    );
    expect(sourceAiChecked('https://blep.art'), isFalse);
    expect(sourceMarksLabel('https://blep.art'), 'NSFW · Mixed');
    // Both boxes checked by hand: NSFW · AI, no Mixed.
    await ContentMarks.instance.setSourceMark(
      'https://bsky.app',
      ai: false,
      marked: true,
    );
    await ContentMarks.instance.setSourceMark(
      'https://bsky.app',
      ai: true,
      marked: true,
    );
    expect(sourceMarksLabel('https://bsky.app'), 'NSFW · AI');
    expect(sourceHiddenWhenNsfwOff('https://bsky.app'), isTrue);
  });

  testWidgets('§273 Pinned section above categories, no repeat', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountsCategoryList(
              pinnedIds: const ['2'],
              identities: [
                identity(1, 'https://e621.net', 'okamiarata'),
                identity(2, 'https://bsky.app', 'okamiarata.bsky.social'),
              ],
              tileBuilder: (context, identity) =>
                  ListTile(title: Text(identity.usernameOrAnon)),
            ),
          ),
        ),
      ),
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(find.text('Pinned'), findsOneWidget);
    expect(top('Pinned') < top('Furry'), isTrue);
    expect(top('okamiarata.bsky.social') < top('Furry'), isTrue);
    // Pinned source is not repeated in General.
    expect(find.text('okamiarata.bsky.social'), findsOneWidget);
    expect(find.text('General'), findsNothing);
  });
}
