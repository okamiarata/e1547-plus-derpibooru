import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StudioCharacter', () {
    test('round-trips through the database row', () {
      final StudioCharacter character = StudioCharacter(
        name: 'Okami Arata',
        type: CharacterType.fursona,
        species: 'Wolf',
        pronouns: 'they/them',
        description: 'A wolf, coyote and Japanese dragon.',
        stories: 'Once upon a time…',
        lore: 'Huehuecoyotl, old coyote.',
        wishes: 'To draw every day.',
        values: 'Kindness.',
        skills: 'Digital illustration.',
        genderIdentity: 'Non-binary',
        sexuality: 'Demisexual',
        images: [
          const CharacterImage(kind: 'local', path: '123_ref.png'),
          const CharacterImage(
            kind: 'url',
            path: 'https://example.com/art.png',
          ),
        ],
        tags: const ['wolf', 'pinkie_pie'],
        tagSource: 'derpibooru.org',
        tagLink: 'https://derpibooru.org/images/3942193',
        tagUpdated: DateTime.utc(2026, 12, 3),
        profileSource: 'f-list.net',
      );
      final StudioCharacter restored = StudioCharacter.fromRow(
        character.toJson(),
      );
      expect(restored.name, 'Okami Arata');
      expect(restored.type, CharacterType.fursona);
      expect(restored.species, 'Wolf');
      expect(restored.pronouns, 'they/them');
      expect(restored.stories, 'Once upon a time…');
      expect(restored.lore, 'Huehuecoyotl, old coyote.');
      expect(restored.wishes, 'To draw every day.');
      expect(restored.values, 'Kindness.');
      expect(restored.skills, 'Digital illustration.');
      expect(restored.genderIdentity, 'Non-binary');
      expect(restored.sexuality, 'Demisexual');
      expect(restored.images, character.images);
      expect(restored.mainImage?.path, '123_ref.png');
      expect(restored.tags, ['wolf', 'pinkie_pie']);
      expect(restored.tagSource, 'derpibooru.org');
      expect(restored.tagLink, 'https://derpibooru.org/images/3942193');
      expect(restored.tagUpdated, DateTime.utc(2026, 12, 3));
      expect(restored.profileSource, 'f-list.net');
    });

    test('tolerates malformed images/tags JSON', () {
      final StudioCharacter character = StudioCharacter.fromRow({
        'id': 1,
        'name': 'Test',
        'type': 'dragon',
        'images': 'not json',
        'tags': '{"broken": true}',
      });
      expect(character.type, CharacterType.oc);
      expect(character.images, isEmpty);
      expect(character.tags, isEmpty);
      expect(character.mainImage, isNull);
    });

    test('copyWith keeps what it is not told to change', () {
      final StudioCharacter character = StudioCharacter(
        name: 'A',
        tags: ['wolf'],
      );
      final StudioCharacter renamed = character.copyWith(name: 'B');
      expect(renamed.name, 'B');
      expect(renamed.tags, ['wolf']);
      expect(renamed.type, CharacterType.oc);
    });
  });

  group('parseCharacterPublicationLink', () {
    test('Philomena image links', () {
      expect(
        parseCharacterPublicationLink('https://derpibooru.org/images/3942193'),
        (host: 'derpibooru.org', kind: 'philomena', id: 3942193),
      );
      expect(
        parseCharacterPublicationLink(
          'https://www.tantabus.ai/images/123?filter_id=2',
        ),
        (host: 'tantabus.ai', kind: 'philomena', id: 123),
      );
      expect(parseCharacterPublicationLink('https://furbooru.org/images/7'), (
        host: 'furbooru.org',
        kind: 'philomena',
        id: 7,
      ));
    });

    test('e621-family post links', () {
      expect(parseCharacterPublicationLink('https://e621.net/posts/1234567'), (
        host: 'e621.net',
        kind: 'e621',
        id: 1234567,
      ));
      expect(
        parseCharacterPublicationLink('https://e926.net/posts/42?foo=bar'),
        (host: 'e926.net', kind: 'e621', id: 42),
      );
      expect(parseCharacterPublicationLink('https://blep.art/posts/99'), (
        host: 'blep.art',
        kind: 'e621',
        id: 99,
      ));
    });

    test('FurAffinity submission links', () {
      expect(
        parseCharacterPublicationLink(
          'https://www.furaffinity.net/view/4483888/',
        ),
        (host: 'furaffinity.net', kind: 'furaffinity', id: 4483888),
      );
    });

    test('Twitter status links', () {
      // Tweet ids are 64-bit snowflakes: parse them instead of
      // writing integer literals (which the `avoid_js_rounded_ints`
      // lint flags).
      final int photoTweetId = int.parse('2128238571848884457');
      expect(
        parseCharacterPublicationLink(
          'https://x.com/NASA/status/2128238571848884457',
        ),
        (host: 'x.com', kind: 'twitter', id: photoTweetId),
      );
      expect(
        parseCharacterPublicationLink(
          'https://twitter.com/NASA/status/2128238571848884457/photo/1',
        ),
        (host: 'x.com', kind: 'twitter', id: photoTweetId),
      );
      expect(parseCharacterPublicationLink('https://x.com/i/status/123'), (
        host: 'x.com',
        kind: 'twitter',
        id: 123,
      ));
      // A profile link is not a publication.
      expect(parseCharacterPublicationLink('https://x.com/NASA'), isNull);
    });

    test('unsupported links return null', () {
      expect(parseCharacterPublicationLink(''), isNull);
      expect(parseCharacterPublicationLink('not a link'), isNull);
      expect(
        parseCharacterPublicationLink('https://derpibooru.org/images/abc'),
        isNull,
      );
      expect(
        parseCharacterPublicationLink('https://derpibooru.org/tags/wolf'),
        isNull,
      );
      expect(
        parseCharacterPublicationLink('https://example.com/view/123'),
        isNull,
      );
    });
  });

  group('flattenE621PostTags', () {
    test('flattens the category map, de-duplicated', () {
      expect(
        flattenE621PostTags({
          'id': 1,
          'tags': {
            'general': ['wolf', 'male'],
            'artist': ['okamiarata'],
            'character': ['wolf'],
            'species': ['wolf'],
            'meta': [],
          },
        }),
        ['wolf', 'male', 'okamiarata'],
      );
      expect(flattenE621PostTags({'id': 1}), isEmpty);
      expect(flattenE621PostTags({'id': 1, 'tags': null}), isEmpty);
    });
  });

  group('furAffinitySubmissionTagsFromHtml', () {
    test('reads keywords, de-duplicating legacy invalid spans', () {
      const String html = '''
        <div class="submission-tags">
          <span class="tags">
            <span><a class="tag-block" data-tag-name="wolf"></a></span>
            <span><a class="tag-block" data-tag-name="male"></a>
              <span class="tag-invalid">male</span></span>
            <span><span class="tag-invalid">solo</span></span>
          </span>
        </div>
      ''';
      expect(furAffinitySubmissionTagsFromHtml(html), ['wolf', 'male', 'solo']);
      expect(furAffinitySubmissionTagsFromHtml('<html></html>'), isEmpty);
    });
  });

  group('CharacterRepository', () {
    late AppDatabase sqlite;
    late CharacterRepository repository;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = CharacterRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('insert, get, update, delete', () async {
      final StudioCharacter character = StudioCharacter(
        name: 'Okami Arata',
        type: CharacterType.fursona,
        species: 'Wolf',
        tags: ['wolf'],
      );
      final int id = await repository.insert(character);
      expect(id, isNotNull);

      final StudioCharacter? loaded = await repository.get(id);
      expect(loaded?.name, 'Okami Arata');
      expect(loaded?.type, CharacterType.fursona);
      expect(loaded?.tags, ['wolf']);
      expect(loaded?.createdAt.year, DateTime.now().year);

      await repository.update(loaded!.copyWith(species: 'Coyote'));
      expect((await repository.get(id))?.species, 'Coyote');

      expect((await repository.all()).length, 1);
      await repository.delete(id);
      expect(await repository.get(id), isNull);
      expect(await repository.all(), isEmpty);
    });

    test('version bumps on every write', () async {
      final int before = CharacterRepository.version.value;
      final int id = await repository.insert(StudioCharacter(name: 'A'));
      expect(CharacterRepository.version.value, before + 1);
      await repository.update((await repository.get(id))!.copyWith(name: 'B'));
      expect(CharacterRepository.version.value, before + 2);
      await repository.delete(id);
      expect(CharacterRepository.version.value, before + 3);
    });

    test('all lists newest-updated first', () async {
      final int first = await repository.insert(StudioCharacter(name: 'First'));
      await repository.insert(StudioCharacter(name: 'Second'));
      await repository.update(
        (await repository.get(first))!.copyWith(name: 'First edited'),
      );
      final List<StudioCharacter> all = await repository.all();
      expect(all.map((c) => c.name), ['First edited', 'Second']);
    });
  });
}
