import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§642 Derpibooru form', () {
    test('3+ tags including rating and artist', () {
      expect(
        validatePhilomenaUploadTags(['pony', 'safe', 'sunset']),
        contains('artist tag'),
      );
      expect(
        validatePhilomenaUploadTags(['pony', 'artist:me', 'sunset']),
        contains('rating tag'),
      );
      expect(
        validatePhilomenaUploadTags(['pony', 'artist:me', 'safe']),
        isNull,
      );
      expect(
        validatePhilomenaUploadTags(['pony', 'artist needed', 'safe']),
        isNull,
      );
      expect(
        validatePhilomenaUploadTags(['pony', 'creator:me', 'safe']),
        isNull,
      );
    });

    test('tappable groups toggle, rating replaces rating', () {
      String text = togglePhilomenaTagText('', 'earth pony');
      expect(text, 'earth_pony');
      text = togglePhilomenaTagText(text, 'oc:name');
      expect(text, 'earth_pony oc:name');
      text = togglePhilomenaTagText(text, 'safe');
      text = togglePhilomenaTagText(text, 'explicit');
      expect(text, 'earth_pony oc:name explicit');
      text = togglePhilomenaTagText(text, 'earth pony');
      expect(text, 'oc:name explicit');
      expect(philomenaTagTextHas(text, 'explicit'), isTrue);
      expect(
        philomenaUploadTagGroups.map((g) => g.label),
        containsAll(['Spoiler', 'Rating', 'Species', 'OC']),
      );
    });

    test('sources capped at 15 valid URLs', () {
      final String many = List.generate(
        16,
        (i) => 'https://x.example/$i',
      ).join('\n');
      expect(validatePhilomenaUploadSourcesText(many), contains('15'));
      expect(validatePhilomenaUploadSourcesText('https://x.example/1'), isNull);
      expect(
        validatePhilomenaUploadSourcesText('not a url'),
        contains('not a valid URL'),
      );
    });

    test('fetch link must be the direct image file', () {
      expect(validatePhilomenaFetchLink('https://cdn.example/art.png'), isNull);
      expect(
        validatePhilomenaFetchLink('https://derpibooru.org/images/123'),
        contains('direct link'),
      );
      expect(validatePhilomenaFetchLink(''), contains('Paste'));
    });

    test('fetch upload sends url + anonymous, no file', () async {
      final Map<String, String> fields = {};
      final List<String> files = [];
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://derpibooru.org'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final FormData data = options.data as FormData;
            fields.addAll(Map.fromEntries(data.fields));
            files.addAll(data.files.map((e) => e.key));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'image': {'id': 456},
                },
              ),
            );
          },
        ),
      );
      final UploadClient client = UploadClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://derpibooru.org',
          username: 'okamiarata',
          headers: {'X-Philomena-Api-Key': 'test-key'},
        ),
      );
      final PhilomenaUploadResult result = await client.uploadPhilomena(
        fetchUrl: 'https://cdn.example/art.png',
        tags: ['pony', 'artist:me', 'safe'],
        anonymous: true,
        sources: ['https://example.com/art'],
      );
      expect(result.imageId, 456);
      expect(fields['url'], 'https://cdn.example/art.png');
      expect(fields['image[anonymous]'], 'true');
      expect(fields['image[sources][0][source]'], 'https://example.com/art');
      expect(files, isEmpty);
    });

    test('preset save/load round-trip', () {
      const PhilomenaUploadPreset preset = PhilomenaUploadPreset(
        tags: 'pony artist:me safe',
        description: '**hi**',
        sources: 'https://x.example/1',
        rating: 'explicit',
        anonymous: true,
        fetchLink: 'https://cdn.example/a.png',
      );
      final PhilomenaUploadPreset loaded = PhilomenaUploadPreset.fromJson(
        preset.toJson(),
      );
      expect(loaded.tags, preset.tags);
      expect(loaded.rating, 'explicit');
      expect(loaded.anonymous, isTrue);
      expect(loaded.fetchLink, preset.fetchLink);
    });

    test('markdown preview converts, upload text untouched', () {
      expect(
        philomenaDescriptionPreviewText(
          '**bold** and *it* [site](https://x.example)',
        ),
        '[b]bold[/b] and [i]it[/i] "site":https://x.example',
      );
    });
  });

  group('§642 Inkbunny multi limits', () {
    ({String fileName, int fileSize, int? width, int? height}) file(
      String name, [
      int size = 10,
      int? width,
      int? height,
    ]) => (fileName: name, fileSize: size, width: width, height: height);

    test('104 files/pages cap', () {
      expect(
        validateInkbunnyMultiFiles(
          files: [for (int i = 0; i < 105; i++) file('p$i.png')],
        ),
        contains('104'),
      );
      expect(
        validateInkbunnyMultiFiles(
          files: [for (int i = 0; i < 104; i++) file('p$i.png')],
        ),
        isNull,
      );
    });

    test('formats, 100 MB, 144 MP, thumbnail 300x300', () {
      expect(
        validateInkbunnyMultiFiles(files: [file('a.bmp')]),
        contains('does not accept'),
      );
      for (final String ext in [
        'png',
        'jpeg',
        'gif',
        'swf',
        'flv',
        'mp4',
        'mp3',
        'doc',
        'json',
        'rtf',
        'txt',
      ]) {
        expect(
          validateInkbunnyMultiFiles(files: [file('a.$ext')]),
          isNull,
          reason: ext,
        );
      }
      expect(
        validateInkbunnyMultiFiles(files: [file('a.png', 101 * 1024 * 1024)]),
        contains('100 MB'),
      );
      expect(
        validateInkbunnyMultiFiles(files: [file('a.png', 10, 20000, 8000)]),
        contains('144 megapixels'),
      );
      expect(
        validateInkbunnyMultiFiles(
          files: [file('a.png')],
          thumbnailSize: (width: 301, height: 100),
        ),
        contains('300x300'),
      );
      expect(
        validateInkbunnyMultiFiles(
          files: [file('a.png')],
          thumbnailSize: (width: 300, height: 300),
        ),
        isNull,
      );
    });

    test('bulk ZIP needs permission', () {
      expect(
        validateInkbunnyMultiFiles(files: [file('bulk.zip')]),
        contains('permission'),
      );
      expect(
        validateInkbunnyMultiFiles(
          files: [file('bulk.zip')],
          bulkZipPermitted: true,
        ),
        isNull,
      );
    });
  });

  group('§642 Inkbunny details', () {
    test('title required, keywords min 4 commas underscores', () {
      const InkbunnySubmissionDetails empty = InkbunnySubmissionDetails();
      expect(empty.problems.join(' '), contains('requires a title'));
      expect(empty.problems.join(' '), contains('at least 4 keywords'));
      const InkbunnySubmissionDetails ok = InkbunnySubmissionDetails(
        title: 'Art',
        keywords: 'male, canine, slice of life, solo',
      );
      expect(ok.keywordList, contains('slice_of_life'));
      expect(ok.problems, isEmpty);
    });

    test('description 100k and rating checkbox required', () {
      final InkbunnySubmissionDetails long = InkbunnySubmissionDetails(
        title: 'Art',
        keywords: 'a, b, c, d',
        description: 'x' * 100001,
        ratingFlags: const {},
      );
      expect(long.problems.join(' '), contains('100000'));
      expect(long.problems.join(' '), contains('rating checkbox'));
    });

    test('details round-trip through item JSON', () {
      const InkbunnySubmissionDetails details = InkbunnySubmissionDetails(
        type: InkbunnySubmissionType.animation,
        characterSheet: true,
        scraps: true,
        title: 'Ref',
        keywords: 'female, feline, fantasy, solo',
        ratingFlags: {InkbunnyRatingFlag.nudity, InkbunnyRatingFlag.sexual},
        pools: 'pool-a, 12',
        friendsOnly: true,
        blockGuests: true,
        keywordSuggestions: false,
        lockComments: true,
        visibility: InkbunnyVisibility.hidden,
        notifyWatchers: false,
      );
      final UploadMultiItem item = const UploadMultiItem(
        fileName: 'a.png',
      ).copyWith(inkbunny: details.toJsonString());
      final UploadMultiItem restored = UploadMultiItem.fromJson(item.toJson());
      final InkbunnySubmissionDetails? loaded =
          InkbunnySubmissionDetails.fromJsonString(restored.inkbunny);
      expect(loaded?.type, InkbunnySubmissionType.animation);
      expect(loaded?.characterSheet, isTrue);
      expect(loaded?.scraps, isTrue);
      expect(loaded?.ratingFlags, contains(InkbunnyRatingFlag.sexual));
      expect(loaded?.visibility, InkbunnyVisibility.hidden);
      expect(loaded?.notifyWatchers, isFalse);
      expect(loaded?.problems, isEmpty);
      expect(
        inkbunnyKeywordGroups.keys,
        containsAll(['Sex', 'Species', 'Themes', 'Other']),
      );
    });
  });

  group('§642 Weasyl types/details', () {
    test('types and multimedia/literary flavours', () {
      expect(
        WeasylSubmissionType.values.map((t) => t.label),
        containsAll([
          'Visual',
          'Literary',
          'Multimedia',
          'Character',
          'Journal',
        ]),
      );
      expect(
        WeasylMultimediaKind.values.map((k) => k.label),
        containsAll(['Music', 'Flash', 'Embed']),
      );
    });

    test('visual 50MB, literary MD/TXT2 PDF10, cover10', () {
      expect(
        validateWeasylVisualFile(fileName: 'a.webp', fileSize: 10),
        isNull,
      );
      expect(
        validateWeasylVisualFile(fileName: 'a.bmp', fileSize: 10),
        contains('JPEG/PNG/GIF/WebP'),
      );
      expect(
        validateWeasylVisualFile(fileName: 'a.png', fileSize: 51 * 1024 * 1024),
        contains('50 MB'),
      );
      expect(
        validateWeasylLiteraryFile(fileName: 'a.md', fileSize: 10),
        isNull,
      );
      expect(
        validateWeasylLiteraryFile(
          fileName: 'a.txt',
          fileSize: 3 * 1024 * 1024,
        ),
        contains('2 MB'),
      );
      expect(
        validateWeasylLiteraryFile(
          fileName: 'a.pdf',
          fileSize: 11 * 1024 * 1024,
        ),
        contains('10 MB'),
      );
      expect(
        validateWeasylCoverFile(fileName: 'c.png', fileSize: 11 * 1024 * 1024),
        contains('10 MB'),
      );
    });

    test('multimedia MP3 15 SWF 50 and embed providers', () {
      expect(
        validateWeasylMultimediaFile(
          fileName: 'a.mp3',
          fileSize: 16 * 1024 * 1024,
        ),
        contains('15 MB'),
      );
      expect(
        validateWeasylMultimediaFile(fileName: 'a.swf', fileSize: 10),
        isNull,
      );
      for (final String link in [
        'https://artist.bandcamp.com/track/x',
        'https://sketchfab.com/3d-models/x',
        'https://soundcloud.com/a/b',
        'https://vimeo.com/123',
        'https://www.youtube.com/watch?v=x',
      ]) {
        expect(validateWeasylEmbedLink(link), isNull, reason: link);
      }
      expect(
        validateWeasylEmbedLink('https://example.com/x'),
        contains('Bandcamp'),
      );
    });

    test('details round-trip, rating adaptation, problems', () {
      expect(WeasylRating.fromRatingWord('explicit'), WeasylRating.explicit);
      expect(WeasylRating.fromRatingWord('safe'), WeasylRating.general);
      const WeasylSubmissionDetails details = WeasylSubmissionDetails(
        type: WeasylSubmissionType.literary,
        literarySource: WeasylLiterarySource.googleDocs,
        googleDocsEmbed: 'https://docs.google.com/document/d/x',
        title: 'Story',
        subcategory: 'Fantasy',
        folder: 'Stories',
        rating: WeasylRating.mature,
        tags: 'red_fox sunset',
        customThumbnail: true,
        critiqueWelcome: true,
        friendsOnly: true,
        noNotifications: true,
      );
      expect(details.problems, isEmpty);
      final WeasylSubmissionDetails? loaded =
          WeasylSubmissionDetails.fromJsonString(details.toJsonString());
      expect(loaded?.type, WeasylSubmissionType.literary);
      expect(loaded?.rating, WeasylRating.mature);
      expect(loaded?.noNotifications, isTrue);
      expect(
        const WeasylSubmissionDetails().problems.join(' '),
        contains('title'),
      );
    });

    test('character bio and journal content', () {
      const WeasylSubmissionDetails character = WeasylSubmissionDetails(
        type: WeasylSubmissionType.character,
        title: 'Ref',
        characterName: 'Okami',
        characterAge: '24',
        characterGender: 'Non-binary',
        characterHeight: '170 cm',
        characterWeight: '60 kg',
        characterSpecies: 'Wolf/coyote/dragon',
        friendsOnly: true,
      );
      expect(character.problems, isEmpty);
      final WeasylSubmissionDetails? loaded =
          WeasylSubmissionDetails.fromJsonString(character.toJsonString());
      expect(loaded?.characterSpecies, 'Wolf/coyote/dragon');
      expect(loaded?.friendsOnly, isTrue);
      expect(
        const WeasylSubmissionDetails(
          type: WeasylSubmissionType.character,
          title: 'Ref',
        ).problems.join(' '),
        contains('character name'),
      );
      const WeasylSubmissionDetails journal = WeasylSubmissionDetails(
        type: WeasylSubmissionType.journal,
        title: 'News',
        journalContent: 'Hello!',
        tags: 'update',
        friendsOnly: true,
      );
      expect(journal.problems, isEmpty);
      expect(
        const WeasylSubmissionDetails(
          type: WeasylSubmissionType.journal,
          title: 'News',
        ).problems.join(' '),
        contains('journal content'),
      );
    });
  });
  group('§642 e621 + DeviantArt menu', () {
    test('e621 composed tags, min 10 other, parent id', () {
      const E621UploadDetails details = E621UploadDetails(
        artists: 'okami_arata',
        contributors: 'helper',
        characterSex: 'male',
        characterCount: 'solo',
        characterNames: 'okami_(character)',
        bodyTypes: 'anthro',
        species: 'canine',
        contentious: 'questionable_content',
        otherTags: 'a b c d e f g h i j',
        parentId: '123',
      );
      expect(details.composedTags, contains('artist:okami_arata'));
      expect(details.composedTags, contains('contributor:helper'));
      expect(details.problems, isEmpty);
      expect(
        const E621UploadDetails(otherTags: 'a b').problems.join(' '),
        contains('at least 10'),
      );
      expect(
        const E621UploadDetails(
          otherTags: 'a b c d e f g h i j',
          parentId: 'x',
        ).problems.join(' '),
        contains('Parent ID'),
      );
      expect(E621Rating.fromRatingWord('explicit').letter, 'e');
      expect(E621Rating.fromRatingWord('safe').letter, 's');
    });

    test('DreamUp AI never default, explicit type only', () {
      expect(DeviantArtSubmitType.deviation.isAi, isFalse);
      expect(DeviantArtSubmitType.deviation.wired, isTrue);
      expect(DeviantArtSubmitType.dreamUp.isAi, isTrue);
      expect(
        DeviantArtSubmitType.dreamUp.blockReason,
        contains('explicitly pick'),
      );
      expect(
        DeviantArtSubmitType.values.map((t) => t.label),
        containsAll(['Deviation', 'Video', 'Publish', 'Sell']),
      );
    });
  });
  test('DA multi 10, title 90, AI marks explicit', () {
    expect(validateDeviantArtMultiCount(10), isNull);
    expect(validateDeviantArtMultiCount(11), contains('10'));
    expect(
      DeviantArtSubmissionDetails(title: 'x' * 91).problems.join(' '),
      contains('90'),
    );
    expect(const DeviantArtSubmissionDetails().aiMark, DeviantArtAiMark.noAi);
    expect(
      deviantArtDeviationExtensions,
      containsAll(['jpg', 'png', 'gif', 'mp4']),
    );
  });
}
