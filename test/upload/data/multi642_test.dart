import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/upload/widget/draft_form.dart';
import 'package:flutter_test/flutter_test.dart';

Identity _identity(String host, [Map<String, String>? headers]) =>
    Identity(id: 1, host: host, username: 'okamiarata', headers: headers);

final Map<String, String> _blueskyHeaders = {
  blueskyDidHeader: 'did:plc:testdid',
  blueskyHandleHeader: 'okamiarata.bsky.social',
  blueskyAccessTokenHeader: 'access-jwt',
  blueskyRefreshTokenHeader: 'refresh-jwt',
};

class _FakeBlueskyApi extends BlueskyApiClient {
  _FakeBlueskyApi()
    : super(
        dio: Dio(),
        store: BlueskySessionStore(headers: _blueskyHeaders),
      );

  int blobUploads = 0;
  Map<String, dynamic>? record;

  @override
  Future<Map<String, dynamic>> postRaw(
    String endpoint, {
    required List<int> bytes,
    required String contentType,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    blobUploads++;
    onSendProgress?.call(bytes.length, bytes.length);
    return {
      'blob': {
        r'$type': 'blob',
        'ref': {r'$link': 'bafy$blobUploads'},
        'mimeType': contentType,
        'size': bytes.length,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> post(
    String endpoint, {
    Map<String, dynamic>? data,
    CancelToken? cancelToken,
  }) async {
    record = (data!['record'] as Map).cast<String, dynamic>();
    return {'uri': 'at://did:plc:testdid/app.bsky.feed.post/abc123'};
  }
}

void main() {
  group('§642 multi-upload capability matrix', () {
    final Identity derpibooru = _identity('https://derpibooru.org', {
      philomenaApiKeyHeader: 'test-key',
    });
    final Identity e621 = _identity('https://e621.net', {
      'authorization': encodeBasicAuth('okamiarata', 'test-key'),
    });
    final Identity furAffinity = _identity('https://furaffinity.net', {
      'cookie': 'a=1; b=2',
    });
    final Identity bluesky = _identity('https://bsky.app', _blueskyHeaders);
    final Identity soFurry = _identity('https://www.sofurry.com');
    final Identity inkbunny = _identity('https://inkbunny.net');
    final Identity pixiv = _identity('https://www.pixiv.net');

    test('only the wired multi route stays selectable', () {
      expect(isEligibleUploadTarget(bluesky, multiUpload: true), isTrue);
      for (final Identity target in [derpibooru, e621, furAffinity]) {
        final UploadTargetGuard guard = uploadTargetGuard(
          target,
          multiUpload: true,
        );
        expect(guard.eligible, isFalse, reason: target.host);
        expect(guard.reason, contains('One file per post'));
        // Single mode is untouched.
        expect(isEligibleUploadTarget(target), isTrue);
      }
    });

    test('multi-capable sites without a wired route say so', () {
      for (final Identity target in [soFurry, inkbunny]) {
        final UploadTargetGuard guard = uploadTargetGuard(
          target,
          multiUpload: true,
        );
        expect(guard.eligible, isFalse, reason: target.host);
        expect(guard.reason, contains('not wired'), reason: target.host);
        expect(guard.reason, contains('HAR'), reason: target.host);
      }
      expect(
        uploadTargetGuard(pixiv, multiUpload: true).reason,
        contains('no official upload API'),
      );
    });

    test('multi validation: count, cap and per-file rules', () {
      expect(
        validateUploadMultiForTarget(
          identity: bluesky,
          type: UploadContentType.artwork,
          files: [(fileName: 'a.png', fileSize: 10)],
        ),
        contains('at least 2'),
      );
      expect(
        validateUploadMultiForTarget(
          identity: bluesky,
          type: UploadContentType.artwork,
          files: [
            for (int i = 0; i < 5; i++) (fileName: 'p$i.png', fileSize: 10),
          ],
        ),
        contains('at most 4'),
      );
      expect(
        validateUploadMultiForTarget(
          identity: bluesky,
          type: UploadContentType.artwork,
          files: [
            (fileName: 'a.png', fileSize: 10),
            (fileName: 'b.gif', fileSize: 10),
          ],
        ),
        contains('b.gif'),
      );
      expect(
        validateUploadMultiForTarget(
          identity: bluesky,
          type: UploadContentType.artwork,
          files: [
            (fileName: 'a.png', fileSize: 10),
            (fileName: 'b.jpg', fileSize: 10),
          ],
        ),
        isNull,
      );
    });
  });

  group('§642 SoFurry per-file rules', () {
    test('types include 3D Model; age adapts from rating', () {
      expect(
        UploadItemType.values.map((t) => t.label),
        containsAll(['Drawing', 'Comic', 'Animation', '3D Model', 'Other']),
      );
      expect(UploadItemAge.fromRatingWord('safe'), UploadItemAge.clean);
      expect(UploadItemAge.fromRatingWord('suggestive'), UploadItemAge.mature);
      expect(
        UploadItemAge.fromRatingWord('questionable'),
        UploadItemAge.mature,
      );
      expect(UploadItemAge.fromRatingWord('explicit'), UploadItemAge.adult);
    });

    test('format/size caps from the SoFurry capture', () {
      expect(
        validateSoFurryMultiFile(fileName: 'a.png', fileSize: 50 << 20),
        isNull,
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.png', fileSize: 51 << 20),
        contains('50 MB'),
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.mp3', fileSize: 100 << 20),
        isNull,
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.mp4', fileSize: 500 << 20),
        isNull,
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.gif', fileSize: 101 << 20),
        contains('100 MB'),
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.txt', fileSize: 21 << 20),
        contains('20 MB'),
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.glb', fileSize: 30 << 20),
        isNull,
      );
      expect(
        validateSoFurryMultiFile(fileName: 'a.zip', fileSize: 10),
        contains('does not accept'),
      );
    });

    test('description required, 5 tags recommended', () {
      final problems = soFurryMultiItemProblems(
        const [
          UploadMultiItem(fileName: 'a.png', title: 'One'),
          UploadMultiItem(
            fileName: 'b.png',
            title: 'Two',
            description: 'Second page',
            tags: 'wolf dragon comic page two',
          ),
        ],
        fileSizes: const [10, 10],
      );
      expect(problems.errors, hasLength(1));
      expect(problems.errors.single, contains('description'));
      expect(problems.warnings, hasLength(1));
      expect(problems.warnings.single, contains('recommends 5 tags'));
    });

    test('series + item tags merge de-duplicated in order', () {
      expect(
        mergedUploadMultiTags(
          seriesTags: const ['Wolf', 'comic'],
          items: const [
            UploadMultiItem(fileName: 'a.png', tags: 'wolf page1'),
            UploadMultiItem(fileName: 'b.png', tags: 'page2, comic'),
          ],
        ),
        ['wolf', 'comic', 'page1', 'page2'],
      );
    });
  });

  group('§642 Bluesky multi post', () {
    test('several images, one post, order and alt kept', () async {
      final _FakeBlueskyApi api = _FakeBlueskyApi();
      final BlueskyUploadResult result = await uploadBlueskyMultiPost(
        api: api,
        images: const [
          (bytes: [1, 2], fileName: 'a.png', altText: 'Page 1'),
          (bytes: [3], fileName: 'b.jpg', altText: 'Page 2'),
          (bytes: [4, 5, 6], fileName: 'c.webp', altText: 'Page 3'),
        ],
        text: 'Series #wolf',
        tags: const ['wolf'],
        ratingWord: 'explicit',
      );
      expect(api.blobUploads, 3);
      final Map<String, dynamic> embed = (api.record!['embed'] as Map)
          .cast<String, dynamic>();
      final List<dynamic> images = embed['images'] as List<dynamic>;
      expect(images, hasLength(3));
      expect(images.map((i) => (i as Map)['alt']), [
        'Page 1',
        'Page 2',
        'Page 3',
      ]);
      expect(result.url.toString(), contains('/post/abc123'));
    });

    test('more than 4 refuses before any upload', () async {
      final _FakeBlueskyApi api = _FakeBlueskyApi();
      await expectLater(
        uploadBlueskyMultiPost(
          api: api,
          images: [
            for (int i = 0; i < 5; i++)
              (bytes: const [1], fileName: 'p$i.png', altText: ''),
          ],
          text: '',
          tags: const [],
          ratingWord: 'safe',
        ),
        throwsA(isA<BlueskyUploadException>()),
      );
      expect(api.blobUploads, 0);
    });
  });

  group('§642 draft round-trip', () {
    test('multi items and series options survive', () {
      const UploadFormData form = UploadFormData(
        title: 'Series',
        multiUpload: true,
        publishImmediately: false,
        applyRatingAll: false,
        multiItems: [
          UploadMultiItem(
            fileName: 'stored_a.png',
            title: 'One',
            description: 'First',
            tags: 'wolf',
            type: UploadItemType.comic,
            age: UploadItemAge.mature,
            category: UploadItemCategory.writing,
            privacy: UploadItemPrivacy.unlisted,
            purchaseLink: 'https://example.com/buy',
            folders: 'Comics, WIP',
            pixelPerfect: true,
            allowDownloads: false,
            workInProgress: true,
          ),
          UploadMultiItem(
            fileName: 'stored_b.glb',
            title: 'Model',
            type: UploadItemType.model3d,
            age: UploadItemAge.adult,
          ),
        ],
      );
      final UploadDraft draft = draftFromFormData(form);
      expect(draft.multiUpload, isTrue);
      expect(draft.publishImmediately, isFalse);
      final UploadFormData back = formDataFromDraft(
        UploadDraft.fromRow(draft.toJson()),
      );
      expect(back.multiUpload, isTrue);
      expect(back.publishImmediately, isFalse);
      expect(back.applyRatingAll, isFalse);
      expect(back.multiItems, hasLength(2));
      expect(back.multiItems.first.description, 'First');
      expect(back.multiItems.first.type, UploadItemType.comic);
      expect(back.multiItems.last.type, UploadItemType.model3d);
      expect(back.multiItems.last.age, UploadItemAge.adult);
      expect(back.multiItems.first.category, UploadItemCategory.writing);
      expect(back.multiItems.first.privacy, UploadItemPrivacy.unlisted);
      expect(
        back.multiItems.first.purchaseLink,
        'https://example.com/buy',
      );
      expect(back.multiItems.first.folders, 'Comics, WIP');
      expect(back.multiItems.first.pixelPerfect, isTrue);
      expect(back.multiItems.first.allowDownloads, isFalse);
      expect(back.multiItems.first.workInProgress, isTrue);
      expect(
        UploadItemCategory.values.map((c) => c.label),
        containsAll([
          'Artwork',
          'Writing',
          'Photography',
          'Music',
          'Video',
          '3D',
          'Games',
        ]),
      );
      // Unscheduling keeps the multi fields.
      final UploadDraft unscheduled = unscheduleDraft(draft);
      expect(unscheduled.multiItems, draft.multiItems);
    });

    test('old draft opens single, publish immediately', () {
      final UploadFormData back = formDataFromDraft(UploadDraft(title: 'Old'));
      expect(back.multiUpload, isFalse);
      expect(back.multiItems, isEmpty);
      expect(back.publishImmediately, isTrue);
      expect(back.applyRatingAll, isTrue);
    });
  });
}
