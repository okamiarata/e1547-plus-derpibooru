import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// SoFurry Gallery tests: query translation, list/detail
/// parsing (incl. Writing and multi-file children), Remix
/// unpacking, browse/search and PAT-first detail.
/// Payload shapes follow the gallery-dl-verified fields; live
/// SoFurry can only be proven on the phone/account.
void main() {
  setUp(clearSoFurryPostRefs);

  Map<String, dynamic> item(
    String id, {
    int rating = 0,
    int type = 11,
    String title = 'A work',
  }) => {
    'id': id,
    'title': title,
    'type': type,
    'rating': rating,
    'publishedAt': '2026-12-01T10:00:00Z',
    'thumbUrl': 'https://sofurryfiles.com/thumb/$id.webp',
    'coverUrl': 'https://sofurryfiles.com/cover/$id.webp',
    'tags': ['wolf', 'blue fur'],
    'likes': 7,
    'author': {'handle': 'somewolf', 'username': 'Some Wolf'},
  };

  group('query translation', () {
    test('author, likes, folder, id, filters', () {
      expect(soFurrySearchQuery('user:somewolf').kind, SoFurryQueryKind.user);
      expect(soFurrySearchQuery('uploader:somewolf').handle, 'somewolf');
      expect(soFurrySearchQuery('fav:somewolf').kind, SoFurryQueryKind.likes);
      final folder = soFurrySearchQuery('folder:somewolf/abc123');
      expect(folder.kind, SoFurryQueryKind.folder);
      final SoFurryFolderPool? parsed = parseSoFurryFolderUrl(
        'https://sofurry.com/u/magwrites/gallery?folder=dePdxN9e',
        title: 'Emily Shaw',
      );
      expect(parsed?.title, 'Emily Shaw');
      expect(parsed?.username, 'magwrites');
      expect(parsed?.poolKey, 'sf-folder:magwrites:dePdxN9e');
      expect(folder.handle, 'somewolf');
      expect(folder.folderId, 'abc123');
      expect(soFurrySearchQuery('id:nKr2zXXm').submissionId, 'nKr2zXXm');
      expect(soFurrySearchQuery('user:somewolf rating:e').rating, 'e');
      expect(
        soFurrySearchQuery('user:somewolf type:writing').writingOnly,
        isTrue,
      );
      expect(soFurrySearchQuery('').kind, SoFurryQueryKind.home);
      // Hot is browse popularity, never the follows feed.
      expect(soFurrySearchQuery('order:rank').popular, isTrue);
      expect(soFurrySearchQuery('order:rank').sortBy, 'popularity');
      expect(soFurrySearchQuery('order:latest').sortBy, 'latest');
      expect(soFurrySearchQuery('order:relevancy').sortBy, 'relevance');
      expect(soFurrySearchQuery('order:views').sortBy, 'views');
      expect(soFurrySearchQuery('order:likes').sortBy, 'likes');
      expect(soFurrySearchQuery('category:video').categories, ['video']);
      expect(soFurrySearchQuery('category:artwork,photography').categories, [
        'artwork',
        'photography',
      ]);
      // Type chips map to the site categories, also on an
      // author grid (never dropped to the all-types home).
      expect(soFurrySearchQuery('type:music').categories, ['music']);
      expect(soFurrySearchQuery('type:video').categories, ['video']);
      expect(soFurrySearchQuery('type:reading').categories, ['writing']);
      expect(soFurrySearchQuery('type:web').categories, ['threedee', 'games']);
      expect(soFurrySearchQuery('user:somewolf type:music').categories, [
        'music',
      ]);
    });

    test('plain words are global text search', () {
      final query = soFurrySearchQuery('blue wolf');
      expect(query.kind, SoFurryQueryKind.search);
      expect(query.text, 'blue wolf');
      expect(soFurrySearchQuery('user:Takkin').kind, SoFurryQueryKind.user);
    });

    test('links parse post and user', () {
      expect(parseSoFurryLink('https://sofurry.com/s/nKr2zXXm')?.kind, 'post');
      expect(
        parseSoFurryLink('https://www.sofurry.com/u/somewolf')?.handle,
        'somewolf',
      );
      expect(parseSoFurryLink('https://example.com/s/x'), isNull);
    });

    test('rating mapping', () {
      expect(soFurryRatingName(0), 's');
      expect(soFurryRatingName(10), 'q');
      expect(soFurryRatingName(20), 'e');
      expect(soFurryRatingName('mature'), 'q');
      expect(soFurryRatingName('???'), 'e');
    });
  });

  group('parsing', () {
    test('list page maps posts and partial marker', () {
      final parsed = soFurryListPageFromJson({
        'submissions': {
          'data': [item('aaa111'), item('bbb222', rating: 20, type: 21)],
          'hasNextPage': true,
        },
      });
      expect(parsed.hasNextPage, isTrue);
      expect(parsed.posts.length, 2);
      expect(parsed.posts.first.uploaderName, 'somewolf');
      expect(parsed.posts.first.rating, Rating.s);
      expect(parsed.posts.first.tags['general'], ['wolf', 'blue_fur']);
      expect(isSoFurryPartialPost(parsed.posts.first), isTrue);
      expect(parsed.posts.last.rating, Rating.e);
      expect(parsed.posts.last.ext, 'txt');
    });

    test('browse deferred promise, pagination meta, numeric kinds', () {
      // HAR 2026-12-10: first browse.data defers
      // resultsPromise as P10; scroll answers submissions
      // with perPage/currentPage/lastPage (100/page).
      final String deferred = [
        jsonEncode([
          {'_1': 2},
          'features/browse/routes/browse',
          {'_3': 4},
          'data',
          {'_5': 6},
          'resultsPromise',
          ['P', 6],
        ]),
        'P6:${jsonEncode([
          {'_8': 9},
          'submissions',
          {'_10': 11, '_21': 22, '_23': 24, '_25': 26, '_27': 28},
          'data',
          [12],
          {'_13': 14, '_15': 16, '_17': 18, '_19': 20},
          'id',
          'clip59',
          'title',
          'Clip',
          'typeId',
          59,
          'categoryId',
          50,
          'total',
          1,
          'perPage',
          100,
          'currentPage',
          1,
          'lastPage',
          1,
        ])}',
      ].join('\n');
      final parsed = soFurryListPageFromJson(deferred);
      expect(parsed.foundList, isTrue);
      expect(parsed.hasNextPage, isFalse);
      expect(parsed.posts.single.ext, 'mp4');

      final last = soFurryListPageFromJson({
        'submissions': {
          'data': [item('album49', type: 49), item('model61', type: 61)],
          'perPage': 100,
          'currentPage': 3,
          'lastPage': 3,
        },
      });
      expect(last.hasNextPage, isFalse);
      expect(last.posts[0].ext, 'mp3');
      expect(last.posts[1].ext, 'html');
    });

    test('browse HTML sibling thumbnails map like author grid', () {
      // Desktop PAT 2026-12-08: user:takkin thumbnails loaded
      // (absolute thumbUrl JSON), Home cards were hide-image
      // icons because browse HTML keeps the image as a sibling
      // of the /s/ link, often relative/protocol-relative.
      final parsed = soFurryListPageFromHtml('''
<html><body>
<article class="card">
  <img src="/thumbs/aaa111.webp" alt="First">
  <a href="/s/aaa111">First</a>
</article>
<article class="card">
  <picture><source srcset="//sofurryfiles.com/thumb/bbb222.webp 1x, //sofurryfiles.com/cover/bbb222.webp 2x"></picture>
  <a href="https://www.sofurry.com/s/bbb222">Second</a>
</article>
<article class="card story">
  <a href="/s/ccc333">A story</a>
</article>
</body></html>''');
      expect(parsed.posts, hasLength(3));
      expect(parsed.posts[0].preview, 'https://sofurry.com/thumbs/aaa111.webp');
      expect(parsed.posts[0].file, parsed.posts[0].preview);
      expect(
        parsed.posts[1].preview,
        'https://sofurryfiles.com/cover/bbb222.webp',
      );
      expect(parsed.posts[2].ext, 'txt');
      expect(parsed.posts[2].preview, isNull);
    });

    test('normal image with description is not writing', () {
      // Phone evidence 2026-12-09 (sofurry.com/s/nrXVYwje):
      // utility classes such as text-sm and the description
      // marked a normal image post writing/txt with Read,
      // keeping its thumbnail instead of the full image.
      final parsed = soFurryListPageFromHtml('''
<html><body>
<article class="card">
  <img src="https://sofurryfiles.com/thumb/nrXVYwje.webp" alt="spaceman">
  <a href="/s/nrXVYwje"><span class="text-sm">spaceman</span></a>
  <p class="text-sm">i love drawing avians, writing about them</p>
</article>
</body></html>''');
      expect(parsed.posts.single.ext, 'webp');
      expect(parsed.posts.single.contentType, GalleryContentType.image);

      final Post listTxt = parsed.posts.single.copyWith(ext: 'txt');
      final Post detail = soFurryPostsFromDetail(
        {
          'submission': {
            'id': 'nrXVYwje',
            'title': 'spaceman birdhand',
            'description': 'i love drawing avians',
            'type': 11,
            'rating': 20,
            'author': {'handle': 'jrjresq'},
            'thumbUrl': 'https://sofurryfiles.com/thumb/nrXVYwje.webp',
            'content': [
              {
                'displayUrl': 'https://sofurryfiles.com/full/nrXVYwje.png',
                'extension': 'png',
                'meta': {'width': 1830, 'height': 2288},
              },
            ],
          },
        },
        submissionId: 'nrXVYwje',
        listPost: listTxt,
      ).single;
      expect(detail.ext, 'png');
      expect(detail.contentType, GalleryContentType.image);
      expect(mediaKindForName(detail.ext), MediaKind.image);
      expect(detail.file, 'https://sofurryfiles.com/full/nrXVYwje.png');
      expect(detail.sample, 'https://sofurryfiles.com/full/nrXVYwje.png');
      expect(detail.description, isNot(contains('Writing submission')));
      expect(soFurryAnnotateCategory([detail], 'writing').single.ext, 'png');

      // Same for a GIF: never txt/Read, full GIF not thumbnail.
      final Post gif = soFurryPostsFromDetail(
        {
          'submission': {
            'id': 'gif1',
            'title': 'A gif',
            'description': 'animated',
            'type': 11,
            'rating': 0,
            'author': {'handle': 'somewolf'},
            'thumbUrl': 'https://sofurryfiles.com/thumb/gif1.webp',
            'content': [
              {
                'displayUrl': 'https://sofurryfiles.com/full/gif1.gif',
                'extension': 'gif',
                'meta': {'width': 800, 'height': 600},
              },
            ],
          },
        },
        submissionId: 'gif1',
        listPost: listTxt,
      ).single;
      expect(gif.ext, 'gif');
      expect(mediaKindForName(gif.ext), MediaKind.video);
      expect(gif.file, 'https://sofurryfiles.com/full/gif1.gif');
      expect(gif.sample, 'https://sofurryfiles.com/full/gif1.gif');
      expect(soFurryAnnotateCategory([gif], 'writing').single.ext, 'gif');

      // Server-filtered browse category=writing: a list
      // partial with only a JPG cover is a writing, so the
      // grid badge is the book, not the image icon.
      final Post coverPartial = parsed.posts.single.copyWith(ext: 'jpg');
      expect(isSoFurryPartialPost(coverPartial), isTrue);
      final Post annotatedCover = soFurryAnnotateCategory([
        coverPartial,
      ], 'writing').single;
      expect(annotatedCover.ext, 'txt');
      expect(annotatedCover.contentType, GalleryContentType.reading);
    });

    test('writing with custom cover is reading, image/GIF stay media', () {
      // Phone evidence 2026-12-10 (capture 1000115320): the
      // first writings carried a custom cover and showed the
      // image badge; later writings showed the book.
      final parsed = soFurryListPageFromJson({
        'submissions': {
          'data': [
            {
              'id': 'coverstory',
              'title': 'Cover story',
              'type': 'story',
              'category': 'story',
              'typeId': 29,
              'categoryId': 20,
              'wordCount': 4200,
              'rating': 20,
              'thumbUrl': 'https://sofurryfiles.com/thumb/coverstory.webp',
              'coverUrl': 'https://sofurryfiles.com/cover/coverstory.jpg',
              'author': {'handle': 'somewolf'},
              'content': [
                {
                  'displayUrl': 'https://sofurryfiles.com/cover/coverstory.jpg',
                  'extension': 'jpg',
                  'meta': {'width': 1200, 'height': 1600},
                },
              ],
            },
            {
              'id': 'idsonly',
              'title': 'Ids only',
              'typeId': 29,
              'categoryId': 20,
              'wordCount': 900,
              'rating': 0,
              'thumbUrl': 'https://sofurryfiles.com/thumb/idsonly.webp',
              'author': {'handle': 'somewolf'},
            },
            {
              'id': 'realart',
              'title': 'Real art',
              'type': 'artwork',
              'category': 'artwork',
              'typeId': 11,
              'categoryId': 10,
              'rating': 0,
              'author': {'handle': 'somewolf'},
              'content': [
                {
                  'displayUrl': 'https://sofurryfiles.com/full/realart.png',
                  'extension': 'png',
                  'meta': {'width': 1830, 'height': 2288},
                },
              ],
            },
            {
              'id': 'realgif',
              'title': 'Real gif',
              'type': 'artwork',
              'category': 'artwork',
              'rating': 0,
              'author': {'handle': 'somewolf'},
              'content': [
                {
                  'displayUrl': 'https://sofurryfiles.com/full/realgif.gif',
                  'extension': 'gif',
                  'meta': {'width': 800, 'height': 600},
                },
              ],
            },
          ],
        },
      });
      expect(parsed.posts[0].ext, 'txt');
      expect(parsed.posts[0].contentType, GalleryContentType.reading);
      expect(
        parsed.posts[0].preview,
        'https://sofurryfiles.com/thumb/coverstory.webp',
      );
      expect(parsed.posts[1].ext, 'txt');
      expect(parsed.posts[1].contentType, GalleryContentType.reading);
      expect(parsed.posts[2].ext, 'png');
      expect(parsed.posts[2].contentType, GalleryContentType.image);
      expect(parsed.posts[2].file, 'https://sofurryfiles.com/full/realart.png');
      expect(parsed.posts[3].ext, 'gif');
      expect(parsed.posts[3].file, 'https://sofurryfiles.com/full/realgif.gif');

      // Detail of a cover story stays writing too.
      final Post detail = soFurryPostsFromDetail(
        {
          'submission': {
            'id': 'coverstory',
            'title': 'Cover story',
            'type': 'story',
            'category': 'story',
            'typeId': 29,
            'categoryId': 20,
            'wordCount': 4200,
            'rating': 20,
            'author': {'handle': 'somewolf'},
            'coverUrl': 'https://sofurryfiles.com/cover/coverstory.jpg',
            'content': [
              {
                'displayUrl': 'https://sofurryfiles.com/cover/coverstory.jpg',
                'extension': 'jpg',
                'meta': {'width': 1200, 'height': 1600},
              },
            ],
          },
        },
        submissionId: 'coverstory',
        listPost: parsed.posts[0],
      ).single;
      expect(detail.ext, 'txt');
      expect(detail.contentType, GalleryContentType.reading);
    });

    test('browse JSON aliases and relative media normalize', () {
      final parsed = soFurryListPageFromJson({
        'submissions': {
          'data': [
            {
              'id': 'rel1',
              'title': 'Relative',
              'thumbnail_url': '//sofurryfiles.com/thumb/rel1.webp',
              'image': {'url': '/cover/rel1.webp'},
            },
          ],
        },
      });
      expect(
        parsed.posts.single.preview,
        'https://sofurryfiles.com/thumb/rel1.webp',
      );
      expect(parsed.posts.single.sample, 'https://sofurry.com/cover/rel1.webp');
      expect(soFurryMediaUrl('data:image/png;base64,AAAA'), isNull);
    });

    test('music item is audio with avatar cover fallback', () {
      final parsed = soFurryListPageFromJson({
        'submissions': {
          'data': [
            {
              'id': 'song1',
              'title': 'A track',
              'type': 41,
              'category': 40,
              'rating': 0,
              'publishedAt': '2026-12-01T10:00:00Z',
              'author': {
                'handle': 'somewolf',
                'avatarUrl': 'https://sofurryfiles.com/avatar.webp',
              },
              'content': [
                {
                  'displayUrl': 'https://sofurryfiles.com/song1.mp3',
                  'extension': 'mp3',
                },
              ],
            },
          ],
          'hasNextPage': false,
        },
      });
      expect(parsed.posts.single.ext, 'mp3');
      expect(parsed.posts.single.type, PostType.audio);
      expect(parsed.posts.single.preview, contains('avatar.webp'));
      expect(parsed.posts.single.sample, contains('avatar.webp'));
      expect(parsed.posts.single.file, contains('song1.mp3'));
    });

    test('video list/detail keep play classification and thumbnail', () {
      final html = soFurryListPageFromHtml('''
<html><body><article class="card video">
  <img src="https://sofurryfiles.com/thumb/clip1.webp" alt="Clip">
  <span class="play-icon" aria-label="Video"></span>
  <a href="/s/clip1">Clip</a>
</article></body></html>''');
      expect(html.posts.single.ext, 'mp4');
      expect(html.posts.single.type, PostType.video);
      expect(html.posts.single.preview, contains('thumb/clip1.webp'));
      expect(html.posts.single.sample, html.posts.single.preview);

      final list = soFurryListPageFromJson({
        'submissions': {
          'data': [
            {
              'id': 'clip2',
              'title': 'Clip two',
              'type': {'slug': 'video'},
              'rating': 0,
              'thumbUrl': 'https://sofurryfiles.com/thumb/clip2.webp',
              'author': {'handle': 'somewolf'},
            },
          ],
        },
      }).posts.single;
      expect(list.ext, 'mp4');
      expect(list.type, PostType.video);

      final detail = soFurryPostsFromDetail(
        {
          'submission': {
            'id': 'clip2',
            'title': 'Clip two',
            'type': 'video',
            'rating': 0,
            'author': {'handle': 'somewolf'},
            'content': [
              {
                'displayUrl': 'https://sofurryfiles.com/clip2.mp4',
                'extension': 'mp4',
              },
            ],
          },
        },
        submissionId: 'clip2',
        listPost: list,
      ).single;
      expect(detail.ext, 'mp4');
      expect(detail.file, contains('clip2.mp4'));
      expect(detail.preview, contains('thumb/clip2.webp'));
      expect(detail.sample, contains('thumb/clip2.webp'));
    });

    test('reading/music/web classify from list, thumbnail survives', () {
      final parsed = soFurryListPageFromJson({
        'submissions': {
          'data': [
            {
              'id': 'story9',
              'title': 'A story',
              'type': 'writing',
              'rating': 0,
              'thumbUrl': 'https://sofurryfiles.com/thumb/story9.webp',
              'author': {'handle': 'somewolf'},
            },
            {
              'id': 'song9',
              'title': 'A song',
              'type': 'music',
              'rating': 0,
              'thumbUrl': 'https://sofurryfiles.com/thumb/song9.webp',
              'coverUrl': 'https://sofurryfiles.com/cover/song9.jpg',
              'author': {'handle': 'somewolf'},
            },
            {
              'id': 'game9',
              'title': 'A game',
              'category': 'games',
              'rating': 0,
              'thumbUrl': 'https://sofurryfiles.com/thumb/game9.webp',
              'author': {'handle': 'somewolf'},
            },
          ],
        },
      });
      expect(parsed.posts[0].ext, 'txt');
      expect(parsed.posts[0].contentType, GalleryContentType.reading);
      expect(parsed.posts[1].ext, 'mp3');
      expect(parsed.posts[1].type, PostType.audio);
      // Cover-only music has no playable file yet.
      expect(parsed.posts[1].file, isNull);
      expect(parsed.posts[1].preview, contains('thumb/song9.webp'));
      expect(parsed.posts[2].ext, 'html');
      expect(parsed.posts[2].contentType, GalleryContentType.web);
      expect(parsed.posts[2].preview, contains('thumb/game9.webp'));

      // Category annotation proves the kind even when the
      // card only carries a JPG cover.
      final annotated = soFurryAnnotateCategory([
        parsed.posts[0].copyWith(ext: 'jpg'),
      ], 'threedee');
      expect(annotated.single.ext, 'html');
      expect(soFurryCategoryExt('writing'), 'txt');
      expect(soFurryCategoryExt('music'), 'mp3');
      expect(soFurryCategoryExt('video'), 'mp4');

      // Detail that lost its type keeps list kind + thumbnail.
      final detail = soFurryPostsFromDetail(
        {
          'submission': {
            'id': 'story9',
            'title': 'A story',
            'rating': 0,
            'author': {
              'handle': 'somewolf',
              'avatarUrl': 'https://sofurryfiles.com/avatar.webp',
            },
            'content': [
              {'displayUrl': 'https://sofurryfiles.com/cover/story9.jpg'},
            ],
          },
        },
        submissionId: 'story9',
        listPost: parsed.posts[0],
      ).single;
      expect(detail.ext, 'txt');
      expect(detail.preview, contains('thumb/story9.webp'));
      expect(detail.sample, contains('thumb/story9.webp'));
    });

    test('detail maps writing text, folders and children', () {
      final List<Post> posts = soFurryPostsFromDetail({
        'submission': {
          'id': 'story1',
          'title': 'Chapter One',
          'description': '<p>Intro</p>',
          'type': 21,
          'rating': 10,
          'publishedAt': '2026-12-01T10:00:00Z',
          'tags': ['wolf'],
          'likes': 3,
          'author': {'handle': 'somewolf'},
          'coverUrl': 'https://sofurryfiles.com/cover/story1.webp',
          'folders': [
            {'id': 'fold1', 'name': 'My Novel'},
          ],
          'content': [
            {
              'displayUrl': 'https://sofurryfiles.com/story1.txt',
              'extension': 'txt',
              'text': 'Once upon a time.',
              'meta': {'wordCount': 4},
            },
            {
              'displayUrl': 'https://sofurryfiles.com/story1b.txt',
              'extension': 'txt',
              'text': 'Second part.',
              'meta': {'wordCount': 2},
            },
          ],
        },
      }, submissionId: 'story1');
      expect(posts.length, 2);
      expect(posts.first.ext, 'txt');
      expect(posts.first.rating, Rating.q);
      expect(posts.first.description, contains('Once upon a time.'));
      expect(posts.first.description, isNot(contains('folder:somewolf')));
      // Folder is a synthetic pool by name, never a hashed
      // numeric pool id (the #898628302 warning tile).
      expect(posts.first.pools, isEmpty);
      final SoFurryFolderPool folder = soFurryFoldersForPost(
        posts.first.id,
      ).single;
      expect(folder.title, 'My Novel');
      expect(folder.username, 'somewolf');
      expect(folder.poolKey, 'sf-folder:somewolf:fold1');
      expect(folder.url, 'https://sofurry.com/u/somewolf/gallery?folder=fold1');
      expect(posts.first.relationships.hasChildren, isTrue);
      expect(posts.last.relationships.parentId, posts.first.id);
      expect(isSoFurryPartialPost(posts.first), isFalse);
    });

    test('list row folders register as detected pools', () {
      // Likes/gallery rows carrying `folders` detect the pool
      // without opening the detail, and the aggregate the
      // Pools page lists contains it exactly once.
      final Post post = soFurryPostFromItem({
        'id': 'likedrow1',
        'title': 'A liked page',
        'type': 11,
        'rating': 0,
        'author': {'handle': 'undeadkitty13'},
        'thumbUrl': 'https://sofurryfiles.com/thumb/likedrow1.webp',
        'folders': [
          {'id': 'carnalbeast', 'name': 'Carnal Beast'},
        ],
        'content': [
          {
            'displayUrl': 'https://sofurryfiles.com/likedrow1.png',
            'extension': 'png',
          },
        ],
      })!;
      final SoFurryFolderPool folder = soFurryFoldersForPost(post.id).single;
      expect(folder.title, 'Carnal Beast');
      expect(folder.cover, contains('likedrow1'));
      final List<SoFurryFolderPool> detected = soFurryDetectedFolderPools()
          .where((pool) => pool.poolKey == folder.poolKey)
          .toList();
      expect(detected.length, 1);
      expect(detected.single.username, 'undeadkitty13');
    });

    test('devalue-packed detail unpacks', () {
      // Root references indices: submission map at 1, author
      // at 2, content list at 3, file at 4.
      final payload = [
        {'submission': 1},
        {
          'id': 'packed1',
          'title': 'Packed',
          'type': 11,
          'rating': 0,
          'author': 2,
          'content': 3,
          'tags': 5,
        },
        {'handle': 'somewolf'},
        [4],
        {
          'displayUrl': 'https://sofurryfiles.com/packed1.png',
          'extension': 'png',
          'meta': 6,
        },
        ['wolf'],
        {'width': 800, 'height': 600},
      ];
      final List<Post> posts = soFurryPostsFromDetail(
        payload,
        submissionId: 'packed1',
      );
      expect(posts.single.uploaderName, 'somewolf');
      expect(posts.single.width, 800);
      expect(posts.single.tags['general'], ['wolf']);
    });

    test('missing submission throws readable error', () {
      expect(
        () => soFurryPostsFromDetail({'nope': true}),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            contains('Sign in with a Personal Access Token'),
          ),
        ),
      );
      // Already signed in: never ask for a PAT again.
      expect(
        () => soFurryPostsFromDetail({'nope': true}, signedIn: true),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Your Personal Access Token was sent'),
              isNot(contains('Sign in with')),
            ),
          ),
        ),
      );
    });
    test('detail HTML fallback: embedded payload and OG merge', () {
      const String html =
          '<html><head><meta property="og:title" content="OG work">'
          '<meta property="og:image"'
          ' content="https://sofurryfiles.com/og1.png"></head>'
          '<body></body></html>';
      final Post listPost = soFurryPostFromItem(item('og1'))!;
      final List<Post> posts = soFurryPostsFromDetailHtml(
        html,
        submissionId: 'og1',
        listPost: listPost,
        signedIn: true,
      );
      expect(posts.single.file, 'https://sofurryfiles.com/og1.png');
      // The OG merge is a completed detail, not a list
      // partial: a partial here left the detail skeleton
      // loading forever (2026-12-08).
      expect(isSoFurryPartialPost(posts.single), isFalse);
      // The largest page image wins over a thumbnail og:image.
      final List<Post> largest = soFurryPostsFromDetailHtml(
        '<html><head><meta property="og:image" '
        'content="https://sofurryfiles.com/thumb-og1.png"></head>'
        '<body><img srcset="https://sofurryfiles.com/small.png 400w, '
        'https://sofurryfiles.com/full.png 1600w"></body></html>',
        submissionId: 'og1',
        listPost: listPost,
        signedIn: true,
      );
      expect(largest.single.file, 'https://sofurryfiles.com/full.png');
      expect(largest.single.sample, 'https://sofurryfiles.com/full.png');
      expect(isSoFurryPartialPost(largest.single), isFalse);
      // Adult-gated page distinguishes from deleted/private.
      expect(
        () => soFurryPostsFromDetailHtml(
          '<html><body>Adult content</body></html>',
          submissionId: 'og1',
          signedIn: true,
        ),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            contains('Adult content this account cannot see'),
          ),
        ),
      );
      expect(
        () => soFurryPostsFromDetailHtml(
          '<html><body>gone</body></html>',
          submissionId: 'og1',
          signedIn: true,
        ),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            contains('deleted or private'),
          ),
        ),
      );
    });
  });

  group('client', () {
    const Identity guest = Identity(
      id: 1,
      host: 'https://sofurry.com',
      username: null,
      headers: null,
    );

    PostClient client(_FakeAdapter adapter, {Identity identity = guest}) =>
        PostClient(
          dio: _dio(adapter),
          pools: PoolClient(dio: _dio(adapter), identity: identity),
          traits: ValueNotifier<Traits>(
            const Traits(
              id: 1,
              userId: null,
              denylist: [],
              homeTags: '',
              avatar: null,
              perPage: null,
            ),
          ),
          identity: identity,
        );

    test(
      'author/folder hit /api/profile; likes hit /u/<handle>/likes',
      () async {
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) => options.uri.path == '/u/somewolf/likes.data',
            (options) => _json({
              'submissions': {
                'data': [item('aaa111')],
                'hasNextPage': true,
              },
            }),
          ),
          (
            (options) => options.uri.path == '/api/profile',
            (options) => _json({
              'submissions': {
                'data': [
                  // Page 2 repeats page 1's item: deduped.
                  item('aaa111'),
                ],
                'hasNextPage': true,
              },
            }),
          ),
        ]);
        final PostClient posts = client(adapter);
        final List<Post> page1 = await posts.page(
          query: {'tags': 'user:somewolf'},
        );
        expect(page1.single.description, 'A work');
        expect(adapter.requests.last.uri.queryParameters['tab'], 'gallery');
        expect(adapter.requests.last.uri.queryParameters['page'], '0');
        final List<Post> page2 = await posts.page(
          page: 2,
          query: {'tags': 'user:somewolf'},
        );
        expect(page2, isEmpty, reason: 'same id deduped across the walk');
        await posts.page(query: {'tags': 'fav:somewolf'});
        // Dynamic handle from the query/session, never hardcoded:
        // the likes section is /u/<handle>/likes(.data).
        expect(adapter.requests.last.uri.path, '/u/somewolf/likes.data');
        // Likes paginates with real page=1,2,3…
        expect(adapter.requests.last.uri.queryParameters['page'], '1');
        expect(
          soFurryLikesUrl('somewolf'),
          'https://sofurry.com/u/somewolf/likes',
        );
        await posts.page(query: {'tags': 'folder:somewolf/fold1'});
        expect(adapter.requests.last.uri.queryParameters['tab'], 'folder');
        expect(adapter.requests.last.uri.queryParameters['folder_id'], 'fold1');
      },
    );

    test('folder pool loader pages and reverses to chapter order', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/api/profile' &&
              options.uri.queryParameters['page'] == '0',
          (_) => _json({
            'submissions': {
              'data': [item('chap2')],
              'hasNextPage': true,
            },
          }),
        ),
        (
          (options) =>
              options.uri.path == '/api/profile' &&
              options.uri.queryParameters['page'] == '1',
          (_) => _json({
            'submissions': {
              'data': [item('chap1')],
              'hasNextPage': false,
            },
          }),
        ),
        (
          (options) => options.uri.path == '/api/profile',
          (_) => _json({
            'submissions': {'data': <Object?>[], 'hasNextPage': false},
          }),
        ),
      ]);
      final result = await client(adapter).soFurryFolderPool(
        folder: const SoFurryFolderPool(
          id: 'dePdxN9e',
          username: 'magwrites',
          title: 'Emily Shaw',
          url: 'https://sofurry.com/u/magwrites/gallery?folder=dePdxN9e',
        ),
      );
      expect(result.folder.title, 'Emily Shaw');
      expect(result.folder.count, 2);
      expect(result.folder.cover, contains('chap1'));
      expect(
        result.posts.map((post) => post.sources.first),
        containsAllInOrder([contains('/s/chap1'), contains('/s/chap2')]),
      );
    });

    test('guest home and plain search hit browse/search JSON', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/api/browse' ||
              options.uri.path == '/browse.data',
          (_) => _json({
            'routeData': {
              'submissions': {
                'data': [item('aaa111')],
                'hasNextPage': false,
              },
            },
          }),
        ),
      ]);
      final PostClient posts = client(adapter);
      final List<Post> home = await posts.page();
      expect(home.single.uploaderName, 'somewolf');
      expect(adapter.requests.last.uri.path, '/browse.data');
      expect(
        adapter.requests.last.uri.queryParameters['_routes'],
        'features/browse/routes/browse',
      );
      final List<Post> found = await posts.page(query: {'tags': 'wolf'});
      expect(found.single.id, home.single.id);
      // Search is browse latest + &q=<text>.
      expect(adapter.requests.last.uri.path, '/browse.data');
      expect(adapter.requests.last.uri.queryParameters['q'], 'wolf');
      expect(adapter.requests.last.uri.queryParameters['sort_by'], 'latest');
    });

    test('Hot order:rank reads browse popularity, not follows', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse.data' &&
              options.uri.queryParameters['sort_by'] == 'popularity',
          (_) => _json({
            'submissions': {
              'data': [item('aaa111')],
              'hasNextPage': false,
            },
          }),
        ),
      ]);
      final PostClient posts = client(adapter);
      final List<Post> hot = await posts.page(query: {'tags': 'order:rank'});
      expect(hot.single.uploaderName, 'somewolf');
      expect(adapter.requests.last.uri.path, '/browse.data');
      expect(
        adapter.requests.last.uri.queryParameters['sort_by'],
        'popularity',
      );
    });

    test('Hot Web partial category keeps tile, continuation quiet', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse.data' &&
              options.uri.queryParameters['sort_by'] == 'popularity' &&
              options.uri.queryParameters['category'] == 'threedee' &&
              options.uri.queryParameters['page'] == '1',
          (_) => _json({
            'submissions': {
              'data': [item('game1')],
              'hasNextPage': true,
            },
          }),
        ),
      ]);
      final PostClient posts = client(adapter);
      final List<Post> hot = await posts.page(
        query: {'tags': 'order:rank category:threedee,games'},
      );
      expect(hot, hasLength(1));
      expect(hot.single.ext, 'html');
      expect(hot.single.contentType, GalleryContentType.web);
      // Page 2 fails/repeats: no banner over shown results.
      final List<Post> next = await posts.page(
        page: 2,
        query: {'tags': 'order:rank category:threedee,games'},
      );
      expect(next, isEmpty);
    });

    test('category reads browse latest server-side, merged', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse.data' &&
              options.uri.queryParameters['category'] == 'artwork',
          (_) => _json({
            'submissions': {
              'data': [item('aaa111')],
              'hasNextPage': false,
            },
          }),
        ),
        (
          (options) =>
              options.uri.path == '/browse.data' &&
              options.uri.queryParameters['category'] == 'photography',
          (_) => _json({
            'submissions': {
              'data': [item('bbb222')],
              'hasNextPage': false,
            },
          }),
        ),
      ]);
      final PostClient posts = client(adapter);
      final List<Post> images = await posts.page(
        query: {'tags': 'category:artwork,photography'},
      );
      expect(images, hasLength(2));
      expect(
        adapter.requests.map((r) => r.uri.queryParameters['sort_by']),
        everyElement('latest'),
      );
      // NSFW on: ephemeral max_rating=20; off would be 0.
      expect(
        adapter.requests.map((r) => r.uri.queryParameters['max_rating']),
        everyElement('20'),
      );
      expect(soFurryMaxRating(nsfwHidden: true), 0);
      expect(soFurryMaxRating(nsfwHidden: false), 20);
    });

    test('combined browse query has each parameter once', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/browse.data',
          (_) => _json({
            'submissions': {
              'data': [item('aaa111')],
              'hasNextPage': false,
            },
          }),
        ),
      ]);
      final PostClient posts = client(adapter);
      await posts.page(query: {'tags': 'Yiff category:artwork'});
      final Uri uri = adapter.requests.last.uri;
      expect(uri.queryParameters, {
        'page': '1',
        'q': 'Yiff',
        'sort_by': 'latest',
        'category': 'artwork',
        'max_rating': '20',
        '_json': '1',
        '_routes': 'features/browse/routes/browse',
      });
    });

    test('browse with no answering route is one readable error', () async {
      final PostClient posts = client(_FakeAdapter([]));
      await expectLater(
        posts.page(),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            contains('guest browse did not answer'),
          ),
        ),
      );
    });

    test(
      '§425 home empty with session retries guest, never No posts',
      () async {
        const Identity signedIn = Identity(
          id: 3,
          host: 'https://sofurry.com',
          username: 'okamiarata',
          headers: {soFurryWebsiteCookieHeader: 'session=fake'},
        );
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) =>
                options.uri.path == '/browse.data' &&
                options.headers.containsKey('Cookie'),
            (_) => _json({
              'submissions': {'data': <Object?>[], 'hasNextPage': false},
            }),
          ),
          (
            (options) => options.uri.path == '/browse.data',
            (_) => _json({
              'submissions': {
                'data': [item('aaa111')],
                'hasNextPage': false,
              },
            }),
          ),
        ]);
        final List<Post> home = await client(
          adapter,
          identity: signedIn,
        ).page();
        expect(home.single.uploaderName, 'somewolf');
      },
    );

    test('§659 guest home empty with max_rating retries site shape', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path == '/browse.data' &&
              options.uri.queryParameters.containsKey('max_rating'),
          (_) => _json({
            'submissions': {'data': <Object?>[], 'hasNextPage': false},
          }),
        ),
        (
          (options) => options.uri.path == '/browse.data',
          (_) => _json({
            'submissions': {
              'data': [item('aaa111')],
              'hasNextPage': false,
            },
          }),
        ),
      ]);
      final List<Post> home = await client(adapter).page();
      expect(home.single.uploaderName, 'somewolf');
      expect(
        adapter.requests.last.uri.queryParameters,
        isNot(contains('max_rating')),
      );
      expect(adapter.requests.last.headers['Accept'], '*/*');
      expect(
        adapter.requests.last.headers['Referer'],
        'https://sofurry.com/browse',
      );
    });

    test(
      '§659 guest home empty everywhere says sign-in may be needed',
      () async {
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) =>
                options.uri.path.contains('browse') ||
                options.uri.path.contains('search') ||
                options.uri.path.contains('submissions'),
            (_) => _json({
              'submissions': {'data': <Object?>[], 'hasNextPage': false},
            }),
          ),
        ]);
        await expectLater(
          client(adapter).page(),
          throwsA(
            isA<SoFurryException>().having(
              (e) => e.message,
              'message',
              contains('signed-in account'),
            ),
          ),
        );
      },
    );

    test('§425 home empty everywhere is honest session error', () async {
      const Identity signedIn = Identity(
        id: 3,
        host: 'https://sofurry.com',
        username: 'okamiarata',
        headers: {soFurryWebsiteCookieHeader: 'session=fake'},
      );
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) =>
              options.uri.path.contains('browse') ||
              options.uri.path.contains('search') ||
              options.uri.path.contains('submissions'),
          (_) => _json({
            'submissions': {'data': <Object?>[], 'hasNextPage': false},
          }),
        ),
      ]);
      await expectLater(
        client(adapter, identity: signedIn).page(),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            contains('sign in again'),
          ),
        ),
      );
    });

    test(
      'PAT Bearer only on api.sofurry.com; web routes carry no Bearer',
      () async {
        const Identity signedIn = Identity(
          id: 2,
          host: 'https://sofurry.com',
          username: 'somewolf',
          headers: {
            soFurryUsernameHeader: 'somewolf',
            soFurryAuthMethodHeader: 'pat',
            soFurryPatHeader: 'test-pat',
          },
        );
        final _FakeAdapter adapter = _FakeAdapter([
          (
            (options) => options.uri.path == '/api/browse',
            (_) => _json({
              'submissions': {
                'data': [item('aaa111')],
                'hasNextPage': false,
              },
            }),
          ),
          (
            (options) => options.uri.path == '/s/aaa111.data',
            (_) => _json({
              'submission': {
                ...item('aaa111'),
                'description': 'Full body',
                'content': [
                  {
                    'displayUrl': 'https://sofurryfiles.com/aaa111.png',
                    'extension': 'png',
                    'meta': {'width': 10, 'height': 10},
                  },
                ],
              },
            }),
          ),
        ]);
        final PostClient posts = client(adapter, identity: signedIn);
        final List<Post> home = await posts.page();
        expect(adapter.requests.first.uri.path, '/browse.data');
        expect(adapter.requests.first.headers['Authorization'], isNull);
        final Post detail = await posts.get(id: home.single.id);
        expect(adapter.requests.last.uri.path, '/s/aaa111.data');
        expect(adapter.requests.last.headers['Authorization'], isNull);
        expect(detail.description, contains('Full body'));
        expect(isSoFurryPartialPost(detail), isFalse);
      },
    );

    test('preset exists and is official', () {
      final SourcePreset? preset = sourcePresetForHost('https://sofurry.com');
      expect(preset?.name, 'SoFurry');
      expect(preset?.isSoFurry, isTrue);
    });
  });
}

Dio _dio(_FakeAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://sofurry.com'))
      ..httpClientAdapter = adapter;

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final (bool Function(RequestOptions) test, handler) in handlers) {
      if (test(options)) return handler(options);
    }
    return _json({'error': 'not found'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
