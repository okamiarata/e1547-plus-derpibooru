import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/contact.dart';
import 'package:e1547/studio/widget/contact_avatar.dart';
import 'package:e1547/studio/widget/image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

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
      final Settings settings = await settingsWith({});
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
      for (final String mode in ['Viewer', 'Feeds', 'Characters', 'Creator']) {
        expect(find.text('Import source — $mode'), findsOneWidget);
      }
      // The custom-host switch lives in Sources; Dev Tools
      // only points at it, never duplicates it.
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('Enable custom hosts'), findsOneWidget);

      await tester.tap(find.text('Import source — Feeds'));
      await tester.tap(find.text('Import source — Characters'));
      expect(tapped, ['feeds', 'characters']);
    });

    testWidgets('Spanish strings follow the language setting', (tester) async {
      final Settings settings = await settingsWith({'interfaceLanguage': 'es'});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(children: [DevToolsSettings(settings: settings)]),
          ),
        ),
      );
      expect(find.text('Importar fuente — Viewer'), findsOneWidget);
      expect(find.text('Import source — Viewer'), findsNothing);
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
