import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/wiki_source.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dedicated adjustments after phone batches A/B/C (2026-12-07):
/// Furbooru uses the Everything base filter like Derpibooru, and
/// Ponybooru plus Twitter/Nitter are no longer offered, without
/// deleting or unrecognizing anything the user already has.
void main() {
  group('Philomena Everything filter sweep', () {
    test('every offered Philomena host sends its Everything id', () {
      expect(philomenaFilterIdForHost('https://derpibooru.org'), 56027);
      expect(philomenaFilterIdForHost('https://tantabus.ai'), 2);
      // Furbooru: /filters names id 2 Everything, id 1 Default;
      // explicit search returns results with 2 and none by default.
      expect(philomenaFilterIdForHost('https://furbooru.org'), 2);
      expect(philomenaFilterIdForHost('www.furbooru.org'), 2);
      expect(philomenaFilterIdForHost('furbooru.org'), 2);
    });

    test('Ponybooru stays recognized but sends no filter id', () {
      // Existing identities and links keep working with the site
      // default; only the offering was removed, no data deleted.
      expect(isPhilomenaHost('https://ponybooru.org'), isTrue);
      expect(philomenaFilterIdForHost('https://ponybooru.org'), isNull);
    });
  });

  group('offered sources', () {
    test('no Ponybooru or Twitter preset; Furbooru and Bluesky stay', () {
      final List<String> names = sourcePresets
          .map((preset) => preset.name)
          .toList();
      expect(names, isNot(contains('Ponybooru')));
      expect(names, isNot(contains('Twitter / X')));
      expect(names, contains('Furbooru'));
      // Bluesky is the offered alternative to Twitter for now.
      expect(names, contains('Bluesky'));
      expect(sourcePresetForHost('https://ponybooru.org'), isNull);
      expect(sourcePresetForHost('https://x.com'), isNull);
      expect(sourcePresetForHost('https://furbooru.org')?.name, 'Furbooru');
    });

    test('no Ponybooru wiki source is offered', () {
      expect(
        galleryWikiSites.map((site) => site.id),
        isNot(contains('ponybooru-tags')),
      );
      expect(
        builtInWikiSites.map((site) => site.sourceHost),
        isNot(contains('ponybooru.org')),
      );
      expect(
        galleryWikiSites.map((site) => site.id),
        contains('furbooru-tags'),
      );
    });
  });
}
