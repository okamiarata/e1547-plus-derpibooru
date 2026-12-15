import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/contact.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:e1547/studio/widget/contact_avatar.dart';
import 'package:e1547/studio/widget/image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Settings> settingsWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return Settings(await SharedPreferences.getInstance());
  }

  group('task 14 interface language', () {
    test('defaults to English and persists Spanish', () async {
      final Settings settings = await settingsWith({});
      expect(settings.normalizedInterfaceLanguage, 'en');
      settings.interfaceLanguage.value = 'es';
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('interfaceLanguage'), 'es');
      final Settings restored = Settings(prefs);
      expect(restored.normalizedInterfaceLanguage, 'es');
    });

    test('unknown values normalize to English', () async {
      final Settings settings = await settingsWith({'interfaceLanguage': 'fr'});
      expect(settings.normalizedInterfaceLanguage, 'en');
    });
  });

  group('task 14 Dev Tools', () {
    testWidgets('one import entry per mode, no custom-host switch', (
      tester,
    ) async {
      final Settings settings = await settingsWith({'devToolsEnabled': true});
      final List<String> tapped = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                DevToolsSettings(
                  settings: settings,
                  onImportViewerSource: () => tapped.add('viewer'),
                  onImportFeedsSource: () => tapped.add('feeds'),
                  onImportCharactersSource: () => tapped.add('characters'),
                  onImportCreatorSource: () => tapped.add('creator'),
                ),
              ],
            ),
          ),
        ),
      );
      for (final String mode in ['Gallery', 'Feeds', 'Fiction', 'Creator']) {
        expect(find.text('Import source — $mode'), findsOneWidget);
      }
      // The custom-host switch lives in Sources; Dev Tools
      // only points at it, never duplicates it. The only
      // switch here is §378 Enable Dev Tools itself.
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text('Enable Dev Tools'), findsOneWidget);
      expect(find.textContaining('Enable custom hosts'), findsOneWidget);

      await tester.ensureVisible(find.text('Import source — Feeds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import source — Feeds'));
      await tester.ensureVisible(find.text('Import source — Fiction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import source — Fiction'));
      expect(tapped, ['feeds', 'characters']);
    });

    test('host checker reports adapter, sign-in and link kind', () {
      final List<String> known = devToolsHostReport(
        'https://ych.art/auction/123',
        es: false,
      );
      expect(known.join('\n'), contains('YCH.art already has one'));
      expect(known.join('\n'), contains('Website session (optional)'));
      expect(known.join('\n'), contains('recognized as post'));

      final List<String> unknown = devToolsHostReport(
        'http://example.com/post/1',
        es: true,
      );
      expect(unknown.join('\n'), contains('todavía no hay'));
      expect(unknown.join('\n'), contains('requieren https'));
      expect(unknown.join('\n'), contains('no se reconoce'));
    });

    test('adapter template lists the fields to gather', () {
      final String template = devToolsAdapterTemplate(es: false);
      for (final String field in [
        'Exact host',
        'Site terms',
        'Sign-in',
        'Browse/home URL',
        'Pagination',
        'Test fixtures',
      ]) {
        expect(template, contains(field));
      }
    });

    test('feed and HTML tester reports use the real parsers', () {
      final FeedParseResult feed = parseFeed(
        '<?xml version="1.0"?> <rss version="2.0"> <channel>'
        ' <title>Example</title> <item> <title>Post</title>'
        ' <link>https://example.com/post/1</link>'
        ' <pubDate>Sat, 12 Dec 2026 12:00:00 +0000</pubDate>'
        ' <category>furry</category></item></channel></rss>',
        feedUrl: 'https://example.com/feed.xml',
      );
      final String feedReport = devToolsFeedReport(feed, es: false).join('\n');
      expect(feedReport, contains('Example — 1 items'));
      expect(feedReport, contains('Tags: furry'));

      final CustomHostSource ych = customHostGallerySources.firstWhere(
        (source) => source.host == 'ych.art',
      );
      final String htmlReport = devToolsHtmlReport(
        ych,
        '<html> <head> <meta property="og:title" content="Art">'
        ' <meta property="og:image"  '
        ' content="https://ych.art/art.jpg"></head><body>'
        ' <a href="/auction/123"><img src="/thumb.jpg"></a>'
        ' </body> </html>',
        pageUrl: 'https://ych.art/auction/123',
        es: false,
      ).join('\n');
      expect(htmlReport, contains('Listing parser: 1 cards'));
      expect(htmlReport, contains('Detail parser:'));
    });

    testWidgets('requirements live in How to use, Dev Tools links', (
      tester,
    ) async {
      final Settings settings = await settingsWith({'devToolsEnabled': true});
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: [DevToolsSettings(settings: settings)]),
            ),
          ),
        ),
      );
      expect(find.text('Check a host or link'), findsOneWidget);
      // §266: no requirement sections in Dev Tools anymore.
      expect(find.text('Requirements every Custom Host obeys'), findsNothing);
      expect(find.text('Gallery adapter'), findsNothing);
      expect(find.text('Make your pages importable by link'), findsNothing);
      expect(find.text('Experiment with the app'), findsNothing);
      expect(find.text('Test a feed URL'), findsOneWidget);
      expect(find.text('HTML tester source'), findsOneWidget);
      expect(find.text('Copy adapter spec template'), findsOneWidget);
      // The link opens How to use at the requirements section.
      await tester.tap(find.text('See full requirements here'));
      await tester.pumpAndSettle();
      expect(find.text('How to use?'), findsOneWidget);
      expect(find.text('Requirements every Custom Host obeys'), findsOneWidget);
      expect(find.text('Gallery adapter'), findsOneWidget);
      expect(find.textContaining('Registry entry'), findsOneWidget);
    });

    testWidgets('Spanish strings follow the language setting', (tester) async {
      final Settings settings = await settingsWith({
        'interfaceLanguage': 'es',
        'devToolsEnabled': true,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(children: [DevToolsSettings(settings: settings)]),
          ),
        ),
      );
      expect(find.text('Importar fuente — Gallery'), findsOneWidget);
      expect(find.text('Import source — Gallery'), findsNothing);
    });
  });

  group('task 14 thumbnails', () {
    testWidgets('avatars decode at avatar size, not full size', (tester) async {
      final StudioCharacter character = StudioCharacter(
        id: 1,
        name: 'Test Wolf',
        images: [CharacterImage.url('https://example.com/big.png')],
      );
      final Contact contact = Contact(
        id: 1,
        name: 'Test Contact',
        image: CharacterImage.url('https://example.com/big.png'),
      );
      await tester.pumpWidget(
        Provider<BaseCacheManager>.value(
          value: DefaultCacheManager(),
          child: MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  CharacterAvatar(character: character),
                  ContactAvatar(contact: contact, radius: 16),
                ],
              ),
            ),
          ),
        ),
      );
      final List<CachedNetworkImage> images = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .toList();
      expect(images, hasLength(2));
      final double dpr = tester.view.devicePixelRatio;
      expect(images[0].memCacheWidth, (40 * dpr).ceil());
      expect(images[0].memCacheHeight, (40 * dpr).ceil());
      expect(images[1].memCacheWidth, (32 * dpr).ceil());
      expect(images[1].memCacheHeight, (32 * dpr).ceil());
    });
  });
}
