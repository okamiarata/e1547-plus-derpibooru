import 'dart:convert';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§643 FurAffinity submission types', () {
    test('capture formats and limits per type', () {
      expect(FurAffinitySubmissionType.artwork.extensions, {
        'jpg',
        'jpeg',
        'png',
        'gif',
      });
      for (final FurAffinitySubmissionType type in [
        FurAffinitySubmissionType.story,
        FurAffinitySubmissionType.poetry,
      ]) {
        expect(type.extensions, {'txt', 'doc', 'docx', 'odt', 'rtf', 'pdf'});
      }
      expect(FurAffinitySubmissionType.music.extensions, {'mp3', 'wav', 'mid'});
      for (final FurAffinitySubmissionType type
          in FurAffinitySubmissionType.values) {
        expect(type.maxFileSizeBytes, 10 * 1024 * 1024);
        expect(type.thumbnailExtensions, {'jpg', 'jpeg', 'png', 'gif'});
      }
      expect(FurAffinitySubmissionType.artwork.routeWired, isTrue);
      expect(FurAffinitySubmissionType.story.routeWired, isFalse);
      expect(FurAffinitySubmissionType.poetry.impliedCategory, '14');
      expect(FurAffinitySubmissionType.music.impliedCategory, '16');
      expect(
        FurAffinitySubmissionType.forFileName('song.mid'),
        FurAffinitySubmissionType.music,
      );
      expect(
        FurAffinitySubmissionType.forFileName('story.docx'),
        FurAffinitySubmissionType.story,
      );
    });

    test('validates file per type', () {
      expect(
        validateFurAffinityUploadFile(
          fileName: 'a.mp3',
          fileSize: 1,
          type: FurAffinitySubmissionType.music,
        ),
        isNull,
      );
      expect(
        validateFurAffinityUploadFile(
          fileName: 'a.flac',
          fileSize: 1,
          type: FurAffinitySubmissionType.music,
        ),
        contains('MP3'),
      );
      expect(
        validateFurAffinityUploadFile(
          fileName: 'a.txt',
          fileSize: 11 * 1024 * 1024,
          type: FurAffinitySubmissionType.poetry,
        ),
        contains('10 MB'),
      );
      expect(
        validateFurAffinityUploadFile(fileName: 'a.webp', fileSize: 1),
        contains('JPG'),
      );
    });

    test('thumbnail optional jpg/png/gif for every type', () {
      expect(validateFurAffinityUploadThumbnail(null), isNull);
      expect(validateFurAffinityUploadThumbnail('thumb.png'), isNull);
      expect(
        validateFurAffinityUploadThumbnail('thumb.webp'),
        contains('JPG, PNG'),
      );
    });

    test('3.7MP resize warning', () {
      expect(furAffinityResizeWarning(width: 1920, height: 1080), isNull);
      expect(
        furAffinityResizeWarning(width: 4000, height: 3000),
        contains('3.7 MPix'),
      );
      expect(furAffinityResizeWarning(), isNull);
    });

    test('UTF-8 plain text rule', () {
      expect(furAffinityTextIsUtf8(utf8.encode('¡Hola, zorro!')), isTrue);
      expect(furAffinityTextIsUtf8([0xE9]), isFalse);
      expect(
        furAffinityUtf8Problem(fileName: 's.txt', bytes: [0xE9]),
        contains('UTF-8'),
      );
      expect(furAffinityUtf8Problem(fileName: 's.docx', bytes: [0xE9]), isNull);
    });

    test('content type matrix keeps FA story/music honest', () {
      const String host = 'https://www.furaffinity.net';
      expect(
        uploadContentTypeBlockReason(host, UploadContentType.artwork),
        isNull,
      );
      expect(
        uploadContentTypeBlockReason(host, UploadContentType.writing),
        contains('UTF-8'),
      );
      expect(
        uploadContentTypeBlockReason(host, UploadContentType.music),
        contains('MP3, WAV or MID'),
      );
      const Identity fa = Identity(
        id: 1,
        host: host,
        username: 'someone',
        headers: {},
      );
      expect(
        validateUploadFileForTarget(
          identity: fa,
          type: UploadContentType.music,
          fileName: 'a.mid',
          fileSize: 1,
        ),
        contains('not wired'),
      );
      expect(uploadContentTypeForFileName('a.mid'), UploadContentType.music);
    });
  });

  group('§643 FurAffinity finalize preview', () {
    FurAffinityFinalizePreview preview({
      List<String> keywords = const ['wolf', 'oc', 'sunset'],
      String ratingWord = 'explicit',
      bool scrap = true,
      bool lockComments = true,
    }) => FurAffinityFinalizePreview(
      type: FurAffinitySubmissionType.artwork,
      title: 'My art',
      description: 'hello',
      keywords: keywords,
      ratingWord: ratingWord,
      category: '2',
      theme: '100',
      species: '6016',
      gender: '10',
      folderIds: const ['42'],
      folderLabels: const ['Sketches'],
      newFolderName: 'Comics',
      scrap: scrap,
      lockComments: lockComments,
    );

    test('fields are exactly the finalize body', () {
      final FurAffinityFinalizePreview p = preview();
      expect(p.fields, {
        'title': 'My art',
        'message': 'hello',
        'keywords': 'wolf oc sunset',
        'rating': '1',
        'atype': '100',
        'species': '6016',
        'gender': '10',
        'cat': '2',
        'scrap': '1',
        'lock_comments': 'on',
      });
      expect(p.ratingLabel, 'Adult');
      expect(p.categoryLabel, 'Artwork (Digital)');
      expect(p.speciesLabel, 'Wolf');
      expect(p.genderLabel, 'Non-Binary');
      expect(p.problems, isEmpty);
      expect(p.lines.join('\n'), contains('new folder "Comics"'));
      expect(p.lines.join('\n'), contains('Comments: locked'));
    });

    test('rating names and keyword rules', () {
      expect(furAffinityRatingLabel('safe'), 'General');
      expect(furAffinityRatingLabel('suggestive'), 'Mature');
      expect(furAffinityRatingLabel('explicit'), 'Adult');
      expect(
        preview(keywords: ['only']).problems.join(),
        contains('at least 3'),
      );
      expect(
        preview(
          keywords: List.generate(200, (i) => 'keyword$i'),
        ).problems.join(),
        contains('500'),
      );
      expect(
        preview(scrap: false, lockComments: false).fields,
        isNot(contains('scrap')),
      );
    });
  });

  group('§643 blep.art shares the e621 form', () {
    test('danbooru family and min-10 general tags', () {
      expect(isDanbooruUploadHost('https://blep.art'), isTrue);
      expect(isDanbooruUploadHost('https://e621.net'), isTrue);
      expect(isDanbooruUploadHost('https://e926.net'), isTrue);
      expect(
        const E621UploadDetails(otherTags: 'a b c').problems.join(),
        contains('blep.art ask at least 10'),
      );
      expect(
        E621UploadDetails(
          otherTags: List.generate(10, (i) => 'tag$i').join(' '),
        ).problems,
        isEmpty,
      );
    });
  });

  group('§643 e926 Safe-only', () {
    final Identity e926 = Identity(
      id: 2,
      host: 'https://e926.net',
      username: 'someone',
      headers: {'authorization': encodeBasicAuth('someone', 'test-key')},
    );
    test('explicit blocks e926 with reason, safe eligible', () {
      expect(isEligibleUploadTarget(e926, rating: 'safe'), isTrue);
      for (final String rating in ['suggestive', 'questionable', 'explicit']) {
        final UploadTargetGuard guard = uploadTargetGuard(e926, rating: rating);
        expect(guard.eligible, isFalse);
        expect(guard.reason, contains('never changed for you'));
      }
    });
  });

  group('§643 Itaku types', () {
    test('post/video/images/single/commission/tag', () {
      expect(ItakuSubmissionType.values.map((t) => t.label), [
        'Post',
        'Video',
        'Images (multi)',
        'Single Image',
        'Commission',
        'Tag',
      ]);
      expect(ItakuSubmissionType.images.isMulti, isTrue);
      expect(
        const ItakuSubmissionDetails(
          type: ItakuSubmissionType.commission,
        ).problems.join(),
        contains('commission info'),
      );
      expect(
        const ItakuSubmissionDetails(
          type: ItakuSubmissionType.tag,
        ).problems.join(),
        contains('tag name'),
      );
      final ItakuSubmissionDetails round =
          ItakuSubmissionDetails.fromJsonString(
            const ItakuSubmissionDetails(
              type: ItakuSubmissionType.images,
              title: 'Set',
            ).toJsonString(),
          )!;
      expect(round.type, ItakuSubmissionType.images);
      expect(round.title, 'Set');
      expect(
        ItakuSubmissionDetails(title: 'x' * 101).problems.join(),
        contains('100'),
      );
      expect(
        ItakuSubmissionDetails(description: 'x' * 5001).problems.join(),
        contains('5000'),
      );
      expect(
        ItakuSubmissionDetails(contentWarning: 'x' * 31).problems.join(),
        contains('30'),
      );
      expect(
        ItakuSubmissionDetails(
          existingImages: List.generate(21, (i) => '$i').join('\n'),
        ).problems.join(),
        contains('20'),
      );
      expect(
        const ItakuSubmissionDetails(
          pollQuestion: 'Pick?',
          pollOptions: 'only',
        ).problems.join(),
        contains('2 options'),
      );
      expect(ItakuRating.fromRatingWord('explicit'), ItakuRating.nsfw);
      expect(
        validateItakuVideoFile(
          fileName: 'v.mp4',
          fileSize: 251 * 1024 * 1024,
        ),
        contains('250 MB'),
      );
      expect(
        validateItakuVideoFile(
          fileName: 'v.mp4',
          fileSize: 251 * 1024 * 1024,
          supporter: true,
        ),
        isNull,
      );
      expect(
        validateItakuImagesFiles(
          fileSizes: [11 * 1024 * 1024],
        ),
        contains('10 MB'),
      );
      expect(
        validateItakuImagesFiles(
          fileSizes: List.filled(26, 10 * 1024 * 1024),
        ),
        contains('250 MB'),
      );
      expect(
        validateItakuSingleImageFile(fileSize: 11 * 1024 * 1024),
        contains('multi uploader'),
      );
      expect(
        const ItakuSubmissionDetails(
          type: ItakuSubmissionType.video,
          title: 'x',
          tags: 'a b',
        ).problems.join(),
        contains('5 tags'),
      );
      expect(
        ItakuSubmissionDetails(
          type: ItakuSubmissionType.commission,
          references: List.generate(9, (i) => '$i').join('\n'),
        ).problems.join(),
        contains('8'),
      );
      expect(
        const ItakuSubmissionDetails(
          type: ItakuSubmissionType.tag,
          tagName: 'two words',
        ).problems.join(),
        contains('underscores'),
      );
    });
  });

  group('§643 Bluesky options', () {
    test('graphemes, hashtags, labels, gates', () {
      expect(blueskyGraphemeCount('hola'), 4);
      expect(blueskyGraphemeCount('e\u0301'), 1);
      expect(blueskyGraphemeCount('👨‍👩‍👧'), 1);
      expect(validateBlueskyUploadText('x' * 301), contains('graphemes'));
      final List<Map<String, dynamic>> facets = blueskyUploadFacets(
        'arte #furry_art #dibujoñ',
      );
      expect(facets.length, 2);
      expect(
        blueskyUploadText(description: 'hi', tags: ['furry art']),
        contains('#furry_art'),
      );
      expect(BlueskySelfLabel.adultsOnly.value, 'porn');
      expect(
        const BlueskyPostOptions().language,
        'es',
      );
      expect(
        const BlueskyPostOptions(
          replyWho: BlueskyReplyWho.nobody,
        ).threadgateAllow,
        isEmpty,
      );
      expect(
        const BlueskyPostOptions(
          replyWho: BlueskyReplyWho.followers,
        ).threadgateAllow!.single[r'$type'],
        contains('followerRule'),
      );
    });
  });

  group('§643 Pixiv types', () {
    test('illustrations/manga/novels/collections limits', () {
      expect(PixivSubmissionType.values.length, 4);
      expect(
        PixivSubmissionDetails(title: 'x' * 33).problems.join(),
        contains('32'),
      );
      expect(
        const PixivSubmissionDetails(
          type: PixivSubmissionType.manga,
        ).problems.join(),
        contains('#Manga'),
      );
      expect(
        PixivSubmissionDetails(
          type: PixivSubmissionType.novels,
          novelText: 'x' * 300001,
        ).problems.join(),
        contains('300000'),
      );
      expect(
        PixivAgeRestriction.fromRatingWord('explicit'),
        PixivAgeRestriction.r18,
      );
    });
  });
}
