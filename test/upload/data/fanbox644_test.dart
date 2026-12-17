import 'dart:convert';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity fanboxIdentity() => Identity(
  id: 644,
  host: 'www.fanbox.cc',
  username: 'okamiarata',
  headers: const {'cookie': 'FANBOXSESSID=redacted'},
);

void main() {
  group('§644 FANBOX post types', () {
    test('Create post types, Blog recommended, content mapping', () {
      expect(FanboxPostType.values.map((t) => t.label), [
        'Blog',
        'Image',
        'File',
        'Text',
        'Video/music',
      ]);
      expect(FanboxPostType.blog.description, contains('Recommended'));
      expect(FanboxPostType.blog.contentType, UploadContentType.writing);
      expect(FanboxPostType.text.contentType, UploadContentType.writing);
      expect(FanboxPostType.image.contentType, UploadContentType.artwork);
      expect(FanboxPostType.videoMusic.contentType, UploadContentType.video);
      expect(FanboxPostType.file.contentType, isNull);
    });

    test('prohibitions kept with the form', () {
      expect(fanboxPostingProhibitions, contains('bestiality'));
      expect(fanboxPostingProhibitions, contains('non-consensual'));
      expect(fanboxPostingProhibitions, contains('Terms of Use'));
      const FanboxSubmissionDetails details = FanboxSubmissionDetails(
        title: 'Post',
      );
      expect(details.problems.join(' '), contains('posting prohibitions'));
    });

    test('Image: cover 1200x630, title 128 required, image required', () {
      expect(fanboxCoverWidth, 1200);
      expect(fanboxCoverHeight, 630);
      expect(validateFanboxCoverSize(width: 1200, height: 630), isNull);
      expect(
        validateFanboxCoverSize(width: 800, height: 600),
        contains('1200x630'),
      );
      expect(validateFanboxCoverSize(), isNull);

      const FanboxSubmissionDetails empty = FanboxSubmissionDetails(
        type: FanboxPostType.image,
        prohibitionsAcknowledged: true,
      );
      expect(empty.problems.join(' '), contains('requires a title'));
      expect(empty.problems.join(' '), contains('requires an image'));
      // Picked Submit file satisfies the required image.
      expect(
        empty.problemsFor(imageAttached: true).join(' '),
        isNot(contains('requires an image')),
      );

      final FanboxSubmissionDetails long = FanboxSubmissionDetails(
        type: FanboxPostType.image,
        title: 'x' * 129,
        image: 'a.png',
        prohibitionsAcknowledged: true,
      );
      expect(long.problems.join(' '), contains('128'));

      const FanboxSubmissionDetails ok = FanboxSubmissionDetails(
        type: FanboxPostType.image,
        title: 'Obra',
        cover: 'cover.png',
        coverWidth: 1200,
        coverHeight: 630,
        image: 'obra.png',
        text: 'texto',
        publishToAll: true,
        comments: FanboxCommentAccess.noOne,
        prohibitionsAcknowledged: true,
      );
      // Only the honest not-wired line remains.
      expect(ok.problems, hasLength(1));
      expect(ok.problems.single, contains('not wired'));
      expect(ok.problems.single, contains('HAR'));
    });

    test('Blog editor blocks, hashtags 6, draft status, custom URL', () {
      final List<FanboxBlogBlock> blocks = parseFanboxBlogBlocks(
        'H: Título\nB: negrita\nLink: https://example.com\n'
        'Image: a.png\nFile: a.zip\nCode: print(1)\ntexto suelto',
      );
      expect(blocks.map((b) => b.kind), [
        FanboxBlogBlockKind.heading,
        FanboxBlogBlockKind.bold,
        FanboxBlogBlockKind.link,
        FanboxBlogBlockKind.image,
        FanboxBlogBlockKind.file,
        FanboxBlogBlockKind.code,
        null,
      ]);

      const FanboxSubmissionDetails blog = FanboxSubmissionDetails(
        title: 'Entrada',
        hashtags: '#furry art #a #b #c #d #e',
        customUrl: 'mi entrada!',
        prohibitionsAcknowledged: true,
      );
      expect(blog.hashtagList, hasLength(7));
      expect(blog.problems.join(' '), contains('at most 6 hashtags'));
      expect(blog.problems.join(' '), contains('custom URL'));
      expect(blog.status, FanboxPostStatus.draft);

      const FanboxSubmissionDetails scheduled = FanboxSubmissionDetails(
        title: 'Entrada',
        status: FanboxPostStatus.scheduled,
        prohibitionsAcknowledged: true,
      );
      expect(scheduled.problems.join(' '), contains('schedule'));
    });

    test('File: one file up to 300 MB, shared fields', () {
      expect(
        validateFanboxFiles([(fileName: 'a.zip', fileSize: 1024)]),
        isNull,
      );
      expect(
        validateFanboxFiles([
          (fileName: 'a.zip', fileSize: 1),
          (fileName: 'b.zip', fileSize: 1),
        ]),
        contains('1 file'),
      );
      expect(
        validateFanboxFiles([
          (fileName: 'big.zip', fileSize: 301 * 1024 * 1024),
        ]),
        contains('300 MB'),
      );
      const FanboxSubmissionDetails file = FanboxSubmissionDetails(
        type: FanboxPostType.file,
        title: 'Pack',
        fileName: 'big.zip',
        fileSizeBytes: 301 * 1024 * 1024,
        hashtags: '#a #b',
        prohibitionsAcknowledged: true,
      );
      expect(file.problems.join(' '), contains('300 MB'));
    });

    test('Text: shared cover/title/text/publish/comments/status/tags', () {
      const FanboxSubmissionDetails text = FanboxSubmissionDetails(
        type: FanboxPostType.text,
        title: 'Nota',
        cover: 'cover.png',
        text: 'hola',
        publishToAll: false,
        schedule: '2026-12-20 10:00',
        comments: FanboxCommentAccess.everyone,
        status: FanboxPostStatus.scheduled,
        hashtags: '#furry',
        prohibitionsAcknowledged: true,
      );
      expect(text.problems, hasLength(1)); // not-wired line only
      final FanboxSubmissionDetails round =
          FanboxSubmissionDetails.fromJsonString(text.toJsonString())!;
      expect(round.type, FanboxPostType.text);
      expect(round.schedule, '2026-12-20 10:00');
      expect(round.status, FanboxPostStatus.scheduled);
      expect(jsonDecode(text.toJsonString()), isA<Map<String, dynamic>>());
    });

    test('Video/music: URL required, YouTube/Vimeo/SoundCloud', () {
      expect(validateFanboxVideoMusicUrl(''), contains('requires a URL'));
      expect(
        validateFanboxVideoMusicUrl('https://example.com/v'),
        contains('YouTube, Vimeo or SoundCloud'),
      );
      for (final String url in [
        'https://www.youtube.com/watch?v=abc',
        'https://youtu.be/abc',
        'https://vimeo.com/123',
        'https://soundcloud.com/artist/track',
      ]) {
        expect(validateFanboxVideoMusicUrl(url), isNull, reason: url);
      }
      const FanboxSubmissionDetails video = FanboxSubmissionDetails(
        type: FanboxPostType.videoMusic,
        title: 'Video',
        cover: 'cover.png',
        embedUrl: 'https://youtu.be/abc',
        hashtags: '#video',
        prohibitionsAcknowledged: true,
      );
      expect(video.problems, hasLength(1)); // not-wired line only
    });

    test('Plan: name 50, JPY amount locked, cover/fan card sizes', () {
      const FanboxPlanDetails plan = FanboxPlanDetails(
        name: 'Apoyo',
        amountJpy: 500,
        cover: 'plan.png',
        coverWidth: 500,
        coverHeight: 320,
        description: 'desc',
        discordRole: 'Supporter',
        fanCard: 'card.png',
        fanCardWidth: 1280,
        fanCardHeight: 800,
      );
      expect(plan.problems, isEmpty);
      expect(plan.amountLocked, isFalse);
      final FanboxPlanDetails changed = plan.copyWith(
        originalAmountJpy: 500,
        amountJpy: 800,
        name: 'x' * 51,
        coverWidth: 100,
        fanCardHeight: 100,
      );
      expect(changed.amountLocked, isTrue);
      expect(changed.problems.join(' '), contains('cannot be changed'));
      expect(changed.problems.join(' '), contains('at most 50'));
      expect(changed.problems.join(' '), contains('500x320'));
      expect(changed.problems.join(' '), contains('1280x800'));
      const FanboxSubmissionDetails withPlan = FanboxSubmissionDetails(
        title: 'Post',
        prohibitionsAcknowledged: true,
        plan: plan,
      );
      final FanboxSubmissionDetails round =
          FanboxSubmissionDetails.fromJsonString(withPlan.toJsonString())!;
      expect(round.plan.amountJpy, 500);
      expect(round.plan.discordRole, 'Supporter');
    });

    test('WildDream types, panel details, guard not wired', () {
      expect(WildDreamSubmissionType.values.map((t) => t.label), [
        'Artwork',
        'Collection Comic',
        'Article',
        'Video',
      ]);
      expect(
        WildDreamSubmissionType.collectionComic.contentType,
        UploadContentType.comic,
      );
      expect(WildDreamSubmissionType.collectionComic.isMulti, isTrue);
      expect(
        WildDreamSubmissionType.article.contentType,
        UploadContentType.writing,
      );
      const WildDreamSubmissionDetails comic = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.collectionComic,
        title: 'Serie',
        pages: 'p1.png\np2.png',
      );
      expect(comic.pageList, ['p1.png', 'p2.png']);
      expect(comic.problems, hasLength(1)); // not-wired line only
      const WildDreamSubmissionDetails emptyArticle =
          WildDreamSubmissionDetails(type: WildDreamSubmissionType.article);
      expect(emptyArticle.problems.join(' '), contains('needs its text'));
      final Identity identity = Identity(
        id: 645,
        host: 'wilddream.net',
        username: 'okamiarata',
        headers: const {},
      );
      final UploadTargetGuard guard = uploadTargetGuard(identity);
      expect(guard.eligible, isFalse);
      expect(guard.reason, contains('Collection Comic'));
      expect(guard.reason, contains('HAR'));
      expect(
        uploadMultiBlockReason(identity.host, UploadContentType.comic),
        contains('not wired'),
      );
      final WildDreamSubmissionDetails round =
          WildDreamSubmissionDetails.fromJsonString(comic.toJsonString())!;
      expect(round.type, WildDreamSubmissionType.collectionComic);
    });

    test('WildDream Artwork limits and marks', () {
      expect(
        validateWildDreamArtworkFiles([
          (fileName: 'a.jpg', fileSize: 1024),
          (fileName: 'b.gif', fileSize: 1024),
        ]),
        isNull,
      );
      expect(
        validateWildDreamArtworkFiles([
          for (int i = 0; i < 11; i++) (fileName: 'a$i.png', fileSize: 1),
        ]),
        contains('at most 10'),
      );
      expect(
        validateWildDreamArtworkFiles([(fileName: 'a.webp', fileSize: 1)]),
        contains('JPG/PNG/GIF'),
      );
      expect(
        validateWildDreamArtworkFiles([
          (fileName: 'big.png', fileSize: 17 * 1024 * 1024),
        ]),
        contains('16 MB'),
      );
      const WildDreamSubmissionDetails art = WildDreamSubmissionDetails(
        title: 'Obra',
        species: 'wolf',
        category: 'illustration',
        copyright: 'Okami Arata',
        rating: 'all ages',
        collection: 'Serie',
        recentTags: 'wolf',
        watermark: true,
        aiConfusion: true,
        mist: true,
      );
      expect(art.original, isTrue);
      expect(art.aiGenerated, isFalse);
      expect(art.allAges, isTrue);
      expect(art.problems, hasLength(1)); // not-wired line only
      const WildDreamSubmissionDetails r18 = WildDreamSubmissionDetails(
        allAges: false,
      );
      expect(r18.problems.join(' '), contains('no R18'));
    });

    test('WildDream Collection title comic cover nav sort', () {
      const WildDreamSubmissionDetails col = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.collectionComic,
        collectionTitle: 'Mi cómic',
        pages: 'b/002.png\na/001.png',
        translation: 'ES',
        collectionDescription: 'Descripción larga',
      );
      expect(col.isComic, isTrue);
      expect(col.firstAsCover, isTrue);
      expect(col.showNavigation, isTrue);
      expect(col.defaultSort, 'filename');
      expect(col.effectiveCollectionTitle, 'Mi cómic');
      expect(col.effectiveCover, 'b/002.png');
      expect(col.sortedCollectionPages, ['a/001.png', 'b/002.png']);
      expect(col.problems, hasLength(1)); // not-wired only
      final WildDreamSubmissionDetails back =
          WildDreamSubmissionDetails.fromJsonString(col.toJsonString())!;
      expect(back.collectionTitle, 'Mi cómic');
      expect(back.translation, 'ES');
      expect(back.collectionDescription, 'Descripción larga');
      const WildDreamSubmissionDetails noTitle = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.collectionComic,
        pages: '001.png',
      );
      expect(noTitle.problems.join(' '), contains('needs its title'));
    });

    test('WildDream Article original reprint source authorization', () {
      const WildDreamSubmissionDetails art = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.article,
        title: 'Artículo',
        articleText: 'Contenido',
        rating: 'all ages',
      );
      expect(art.articleKind, 'original');
      expect(art.problems, hasLength(1));
      const WildDreamSubmissionDetails reprint = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.article,
        articleText: 'Contenido',
        articleKind: 'reprint',
      );
      expect(reprint.problems.join(' '), contains('needs its source'));
      expect(reprint.problems.join(' '), contains('needs its authorization'));
      final WildDreamSubmissionDetails ok = reprint.copyWith(
        articleSource: 'https://example.com/a',
        articleAuthorization: 'Permiso del autor',
      );
      expect(ok.problems, hasLength(1));
      expect(
        WildDreamSubmissionDetails.fromJsonString(
          ok.toJsonString(),
        )!.articleAuthorization,
        'Permiso del autor',
      );
    });

    test('WildDream Video Bilibili repost own uid animal', () {
      expect(
        isWildDreamBilibiliUrl('https://www.bilibili.com/video/BV1'),
        isTrue,
      );
      expect(isWildDreamBilibiliUrl('https://b23.tv/abc'), isTrue);
      expect(isWildDreamBilibiliUrl('https://youtube.com/watch?v=1'), isFalse);
      const WildDreamSubmissionDetails vid = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.video,
        videoUrl: 'https://www.bilibili.com/video/BV1',
        videoUid: '12345',
        videoProfile: 'okamiarata',
        animal: true,
      );
      expect(vid.original, isTrue);
      expect(vid.allAges, isTrue);
      expect(vid.problems, hasLength(1));
      const WildDreamSubmissionDetails bad = WildDreamSubmissionDetails(
        type: WildDreamSubmissionType.video,
        videoUrl: 'https://youtube.com/watch?v=1',
      );
      expect(bad.problems.join(' '), contains('Bilibili repost only'));
      expect(bad.problems.join(' '), contains('own Bilibili uid'));
    });

    test('draft multi item carries FANBOX details', () {
      const UploadMultiItem item = UploadMultiItem(
        fileName: 'a.png',
        fanbox: '{"type":"image","title":"Obra"}',
      );
      final UploadMultiItem round = UploadMultiItem.fromJson(
        jsonDecode(jsonEncode(item.toJson())) as Map<String, dynamic>,
      );
      expect(round.fanbox, item.fanbox);
      expect(
        FanboxSubmissionDetails.fromJsonString(round.fanbox)!.type,
        FanboxPostType.image,
      );
    });

    test('target guard, multi and content type: not wired, HAR', () {
      final Identity identity = fanboxIdentity();
      for (final UploadContentType type in UploadContentType.values) {
        final UploadTargetGuard guard = uploadTargetGuard(
          identity,
          contentType: type,
        );
        expect(guard.eligible, isFalse, reason: type.name);
        expect(guard.reason, contains('not wired'));
        expect(guard.reason, contains('HAR'));
        expect(
          uploadContentTypeBlockReason(identity.host, type),
          contains('not wired'),
        );
      }
      expect(
        uploadTargetGuard(identity, multiUpload: true).reason,
        contains('not wired'),
      );
      expect(
        uploadMultiBlockReason(identity.host, UploadContentType.artwork),
        contains('create-post'),
      );
    });

    test('adaptation preview: equivalents, hashtags capped, not sent', () {
      final UploadAdaptation adaptation = adaptUploadForHost(
        host: 'www.fanbox.cc',
        rating: 'explicit',
        title: 'Obra',
        description: 'texto',
        tagText: 'a b c d e f g',
        sources: const [],
        anonymous: false,
        contentType: UploadContentType.artwork,
        fileName: 'obra.png',
        thumbnailChosen: true,
      );
      expect(adaptation.wired, isFalse);
      expect(adaptation.tags, hasLength(6));
      expect(adaptation.notes.join(' '), contains('not wired'));
      expect(adaptation.notes.join(' '), contains('HAR'));
    });
  });
}
